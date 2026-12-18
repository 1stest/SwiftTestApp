-- Run this once in the Supabase SQL editor. Stores the ignored and complete lists from the website.

alter table public.sheets add column if not exists supervised jsonb;
