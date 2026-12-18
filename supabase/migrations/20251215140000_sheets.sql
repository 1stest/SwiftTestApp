-- Run this once in the Supabase SQL editor for project jrffddxzaiseucsquqfy.

create or replace function public.clean_text(value text)
returns text
language sql
immutable
as $$
  select nullif(regexp_replace(btrim(coalesce(value, '')), '\s+', ' ', 'g'), '');
$$;

create or replace function public.clean_sections(sections jsonb)
returns jsonb
language plpgsql
immutable
as $$
declare
  section jsonb;
  result jsonb := '[]'::jsonb;
  note jsonb;
  cleaned_notes jsonb;
  check_item jsonb;
  cleaned_checks jsonb;
  tyre jsonb;
  cleaned_tyres jsonb;
  cell jsonb;
  cleaned_cells jsonb;
  cleaned_text text;
begin
  if sections is null or jsonb_typeof(sections) <> 'array' then
    return '[]'::jsonb;
  end if;

  for section in select value from jsonb_array_elements(sections)
  loop
    cleaned_notes := '[]'::jsonb;
    for note in select value from jsonb_array_elements(coalesce(section->'notes', '[]'::jsonb))
    loop
      cleaned_text := public.clean_text(note->>'text');
      if cleaned_text is not null or nullif(note->>'rating', '') is not null then
        cleaned_notes := cleaned_notes || jsonb_build_array(
          note || jsonb_build_object('text', coalesce(cleaned_text, ''))
        );
      end if;
    end loop;

    cleaned_checks := '[]'::jsonb;
    for check_item in select value from jsonb_array_elements(coalesce(section->'checks', '[]'::jsonb))
    loop
      cleaned_text := public.clean_text(check_item->>'text');
      cleaned_checks := cleaned_checks || jsonb_build_array(
        check_item || jsonb_build_object('text', coalesce(cleaned_text, ''))
      );
    end loop;

    cleaned_tyres := '[]'::jsonb;
    for tyre in select value from jsonb_array_elements(coalesce(section->'tyres', '[]'::jsonb))
    loop
      cleaned_cells := '[]'::jsonb;
      for cell in select value from jsonb_array_elements(coalesce(tyre->'cells', '[]'::jsonb))
      loop
        cleaned_text := public.clean_text(cell->>'text');
        cleaned_cells := cleaned_cells || jsonb_build_array(
          cell || jsonb_build_object('text', coalesce(cleaned_text, ''))
        );
      end loop;
      cleaned_tyres := cleaned_tyres || jsonb_build_array(
        tyre || jsonb_build_object('cells', cleaned_cells)
      );
    end loop;

    result := result || jsonb_build_array(
      section || jsonb_build_object(
        'notes', cleaned_notes,
        'checks', cleaned_checks,
        'tyres', cleaned_tyres,
        'answer', coalesce(public.clean_text(section->>'answer'), '')
      )
    );
  end loop;

  return result;
end;
$$;

create table if not exists public.sheets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  original jsonb not null,
  cleaned jsonb not null default '[]'::jsonb,
  supervised jsonb
);

create table if not exists public.external_cache (
  cache_key text primary key,
  payload jsonb not null,
  fetched_at timestamptz not null default now()
);

create or replace function public.prepare_sheet()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  if tg_op = 'INSERT' or new.original is distinct from old.original then
    new.cleaned = public.clean_sections(new.original);
  end if;
  return new;
end;
$$;

drop trigger if exists sheets_prepare on public.sheets;
create trigger sheets_prepare
  before insert or update on public.sheets
  for each row
  execute function public.prepare_sheet();

alter table public.sheets enable row level security;
alter table public.external_cache enable row level security;

drop policy if exists sheets_select on public.sheets;
create policy sheets_select on public.sheets
  for select to authenticated
  using (user_id = auth.uid());

drop policy if exists sheets_insert on public.sheets;
create policy sheets_insert on public.sheets
  for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists sheets_update on public.sheets;
create policy sheets_update on public.sheets
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

grant select, insert, update on table public.sheets to authenticated;
grant execute on function public.clean_text(text) to authenticated;
grant execute on function public.clean_sections(jsonb) to authenticated;
grant execute on function public.prepare_sheet() to authenticated;

do $$
begin
  alter publication supabase_realtime add table public.sheets;
exception
  when duplicate_object then null;
end $$;
