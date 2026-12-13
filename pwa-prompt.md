Build a small installable PWA for testing, hosted as a static site on Netlify. No backend and no email. Two screens: login, then a speech-to-text sheet.

## Login

Username `Zach`, password `123`. The username is case-sensitive; ignore spaces at the ends. Wrong details stay on the page and show "Wrong username or password." A correct login opens the sheet. Check the password in the browser only.

## Sheet

One section at a time, in order: Name, Date, Notes. Show the title and the step, such as "2 of 3", plus a text box.

- **Listen / Stop** uses the browser Web Speech API. While listening, recognized words replace the text box, including partial results. Stop leaves the text in place and turns the microphone off. If speech is unavailable, show a short red error.
- **Redo** clears the box and starts listening again.
- **Remove text** clears the box and stays on this title.
- **Next** keeps the answer and shows the next title. On Notes, Next shows the finished sheet: the three titles and their answers.
- **Back** returns to the previous title without losing answers.

Do not email, download, or build a CSV. No extra menu or other pages.

## PWA

Static HTML, CSS, and JavaScript. Include a web app manifest, a service worker that caches the app shell, and a `netlify.toml`. Mobile first. Speech needs HTTPS and a browser such as Chrome; it does not need to work offline.
