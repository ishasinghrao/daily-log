# The Daily List

A daily log you can open on any device: a to-do list, finished tasks, an hour-by-hour log, notes, progress pie charts and a diary you can page through.
Anyone you share the link with can create their own account. Every person's diary is private to them.

It's free to run: the page is hosted on **GitHub Pages** and the diaries are stored in **Supabase**.

---

## Step 1: Create the database (Supabase, about 5 minutes)

1. Go to **supabase.com**, sign up (free) and click **New project**. Pick any name and a database password, and choose the region closest to you. Wait a minute while it sets up.
2. In the left menu open **SQL Editor** → **New query**. Paste everything from `setup.sql` and click **Run**. You should see "Success".
3. Open **Project Settings → API** (in newer dashboards: **API Keys** and **Data API**). Copy two things:
   - the **Project URL**, which looks like `https://abcdxyz.supabase.co`
   - the **anon public** key (newer projects may call it the **publishable** key). Either one works.

   ⚠️ Never use the **service_role** or **secret** key. That one must stay private.

## Step 2: Put your keys in the page

Open `index.html` in any text editor (Notepad or TextEdit is fine). Near the top, replace the two placeholder values:

```js
window.DAILYLOG_CONFIG={
  url:'https://abcdxyz.supabase.co',
  anonKey:'eyJhbGciOi...your-long-key...'
};
```

The anon key is meant to be public. The security rules from `setup.sql` make sure people can only reach their own diary.

## Step 3: Put it on GitHub Pages

1. On **github.com** click **New repository**, name it `daily-log`, set it to **Public** and click **Create**.
2. Click **uploading an existing file**, drag in `index.html` (plus `README.md` and `setup.sql` if you like), and click **Commit changes**.
3. Open **Settings → Pages**. Under *Branch* choose **main** and **/ (root)**, then click **Save**.
4. After 1–2 minutes your site is live at `https://YOUR-USERNAME.github.io/daily-log/`.

## Step 4: Tell Supabase your website address

This makes the email links (confirm account, sign-in link, reset password) open your site.

1. In Supabase open **Authentication → URL Configuration**.
2. Set **Site URL** to `https://YOUR-USERNAME.github.io/daily-log/`
3. Under **Redirect URLs** click **Add URL** and add the same address.

## Done: share the link

Anyone who opens the link can **Create account** with their email and a password, or use **Email me a sign-in link**. Each person sees only their own days.

---

## Friends: compare logs

Click **Friends** to send a request by email. Once the other person **accepts**, you can both open **Compare & view**: your day and theirs side by side, with done/planned counts, hours logged and a 7-day chart. Use ‹ › to move through dates.

- Sharing only starts after the request is accepted, and it's read-only: friends can never change your log.
- Either person can **Remove** the friendship at any time, and access stops immediately.
- Set **Your name** in the Friends panel so friends see your name instead of your email.
- The database enforces all of this (see the FRIENDS section of `setup.sql`), not just the page.

> **Updating from an earlier version?** Run `setup.sql` again in the Supabase SQL Editor. It's safe to re-run and adds the friends tables.

## Live news in the banner

The scrolling banner shows people who inspire you **and** the latest headlines for the current mode's field (startups, women leaders, medicine, engineering, Google).
A free GitHub Action (`.github/workflows/news.yml`) fetches them once a day from Google News and saves `news.json`. To refresh straight away, open the **Actions** tab → **Refresh news banner** → **Run workflow**. To change the topics, edit `QUERIES` in `scripts/fetch_news.py`.

## Email reminders (15 minutes before a task's time)

Tasks with a "by" time can email their owner 15 minutes before. It uses **Brevo** (free: 300 emails/day) and a job inside Supabase that checks every minute.

1. Sign up free at **brevo.com**.
2. **Add a sender:** Brevo → *Senders, Domains & Dedicated IPs* → **Senders** → **Add a sender**. Use your own email and confirm the code Brevo sends you.
3. **Create an API key:** Brevo → *SMTP & API* → **API Keys** → **Generate a new API key**. Copy it (starts with `xkeysib-`).
4. Open `reminders.sql`, replace `PASTE_YOUR_BREVO_API_KEY` and `PASTE_YOUR_VERIFIED_SENDER_EMAIL`, then paste the whole file into Supabase → **SQL Editor** → **Run**. Do this in Supabase only and keep the key private.
5. Each person can turn reminders on/off under **Friends → Your profile**. Their time zone is picked up automatically when they open the site.

**Bonus, fixes "email rate limit exceeded":** Brevo → *SMTP & API* → **SMTP** tab → generate an SMTP key. In Supabase → **Authentication → Emails → SMTP Settings**, turn on custom SMTP: host `smtp-relay.brevo.com`, port `587`, username = your Brevo SMTP login, password = the SMTP key, sender = your verified email. Then raise the limit under **Authentication → Rate Limits**.

## Good to know

- **Email confirmation:** by default Supabase asks new users to confirm their email. Supabase's built-in email sender only sends a few emails per hour, which is fine for a handful of friends. To let people start straight away, turn off **Confirm email** under **Authentication → Sign In / Providers → Email**. For many users, connect your own email service under **Authentication → Emails → SMTP settings**.
- **History is permanent.** Every day is saved to your account. Use **Open diary** to flip through past days like pages, or the arrows, date picker and 14-day strip to jump to any date and edit it.
- **Offline:** if you lose internet, changes are kept on the device and upload automatically when you're back online.
- **Free plan pause:** Supabase pauses free projects after about a week with no visitors. Your data is kept. Open the Supabase dashboard and click **Restore** if that happens, or just use it regularly.
- **Updating the page later:** edit `index.html` and upload it again to the same repository. Nobody's data is affected.
