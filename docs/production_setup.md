# Setting up a production server

This sets up the site on one Ubuntu server (22.04 or later).
It starts at the server's IP address over plain http, and you add a domain name and TLS when you're ready.
The examples use Azure, but nothing depends on it.

> [!WARNING]
> Until you add a domain name, the site isn't encrypted.
> Anyone on the network path can read passwords and take over logins.
> Before then, only let yourself in (step 1) and log in through an SSH tunnel (step 3).

## 1. Create the server

* Ubuntu 24.04 LTS, with at least 2 GB of memory. Building Ruby and some gems can run out of memory on less.
* Give it a **static** public IP address, so it doesn't change when the server is stopped.
* In the network security group (Azure's firewall), add inbound rules:

| Port | Now | After you add a domain |
| --- | --- | --- |
| 22 (SSH) | your IP address only | your IP address only |
| 80 (http) | your IP address only | anyone |
| 443 (https) | closed | anyone |

Don't open 9001, the app server only listens to the server itself.

## 2. Run the setup script

SSH in as your normal user, then:

```sh
sudo apt-get update && sudo apt-get install -y git
sudo git clone https://github.com/furryalien/lobsters.git /srv/lobsters
sudo /srv/lobsters/script/setup-ubuntu --production \
  --name "My Site" --host 203.0.113.5 --admin alice --email alice@example.com
```

Replace the name, the server's public IP address, and the username and email address for your administrator account.
You can run the script from any directory, but the repo can't be in a home directory because the web server can't read those.

Near the end it prints your **password, which it only shows once**.

If it stops with an error, fix the problem and run the same command again. It skips what's already done.

## 3. Log in

Until you have TLS, use an SSH tunnel so your password is encrypted on the way.
Run this on your own computer, leave it running, and open <http://localhost:3000>:

```sh
ssh -L 3000:127.0.0.1:9001 USER@203.0.113.5
```

Then:

* Change your password in Settings.
* Rename the example category and tag at `/tags`.
* Replace the text in `app/views/about/site.html.erb`. `chat.html.erb` and `privacy.html.erb` in the same directory are still lobste.rs's own pages, so rewrite those too.
  Make these changes in your fork and [update](#updating) the server, so they don't get in the way of later updates.

Inviting people works before you set up email: the site shows you the link to give them.
Wait until you have TLS, because they'll choose a password when they open it.

## 4. Add a domain name and TLS

1. At your DNS provider, add an `A` record from the domain to the server's public IP address.
   Don't add an `AAAA` record unless the server has a public IPv6 address.
2. Open ports 80 and 443 to anyone. Let's Encrypt connects to them to check that you control the domain.
3. Run:

   ```sh
   sudo /srv/lobsters/script/set-domain example.com
   ```

   Add `--www` to also redirect `www.example.com`, which needs its own DNS record.

This gets a free certificate, which Caddy renews by itself, and switches every link to `https://example.com`.
The old http and IP addresses redirect there.
If the site doesn't come up in two minutes, the script goes back to the old address and tells you where to look.
Everyone has to log in again at the new address.

Don't have a domain? In Azure you can give the public IP address a DNS name label, and use the `LABEL.REGION.cloudapp.azure.com` name it makes.

Run the same command to change domains later. To go back to an IP address, or if the server's address changes:

```sh
sudo /srv/lobsters/script/set-domain --no-tls 203.0.113.5
```

Browsers that visited over https refuse to use http for that domain for one day.
When you're sure you're staying on https, raise `SITE_HSTS_SECONDS` in the settings to `31536000`, a year.

## Settings

Settings are in `/etc/lobsters/env`. Edit them with `sudoedit /etc/lobsters/env`, then restart the site:

```sh
sudo systemctl restart lobsters-web lobsters-jobs
```

Use `script/set-domain` to change `SITE_DOMAIN` and `SITE_TLS`, because the web server has to match.

### Email

Email is off at first, so there are no password resets or notifications.
Set up a domain first, because messages come from `nobody@` your domain.
Azure blocks sending on port 25 for most subscriptions, so use an email service on port 587.
Get the service to accept mail from your domain, delete the `MAIL_DELIVERY` line, and fill in the `SMTP_` lines:

```sh
SMTP_HOST="smtp.example.com"
SMTP_PORT="587"
SMTP_STARTTLS_AUTO="true"
SMTP_USERNAME="..."
SMTP_PASSWORD="..."
```

Put a backslash before any `"`, `$`, `` ` ``, or `\` in the password.

### Open signups

People need an invitation to join. Adding `OPEN_SIGNUPS="true"` lets anyone sign up.
The site can't defend itself from spammers, so only do that for a few days at a time.

## Updating

```sh
sudo /srv/lobsters/script/production-run git pull --ff-only
sudo /srv/lobsters/script/setup-ubuntu --production
```

The second command installs anything new, backs up the database, updates it, and restarts the site.
The site is down for the last part, usually less than a minute.
It keeps your settings, domain, and certificate.

## Backups

The database is copied to `/var/lib/lobsters/backups` every night and kept for 14 days.
To make one now:

```sh
sudo /srv/lobsters/script/production-run script/production/backup
```

**These are on the same disk as the site**, so they don't help if you lose the server.
Turn on Azure Backup for the VM, or regularly copy that directory and `/etc/lobsters/env` somewhere private.

To restore one:

```sh
sudo systemctl stop lobsters-web lobsters-jobs
cd /srv/lobsters
sudo mkdir /var/lib/lobsters/replaced
sudo sh -c 'mv storage/primary.sqlite3* /var/lib/lobsters/replaced/'
sudo sh -c 'gunzip -c /var/lib/lobsters/backups/primary-DATE.sqlite3.gz > storage/primary.sqlite3'
sudo chown lobsters:lobsters storage/primary.sqlite3
sudo systemctl start lobsters-web lobsters-jobs
```

## Day to day

| Task | Command |
| --- | --- |
| Is it running? | `systemctl status lobsters-web lobsters-jobs caddy` |
| App errors | `sudo journalctl -u lobsters-web -u lobsters-jobs -n 100` |
| Certificate and web server errors | `sudo journalctl -u caddy -n 100` |
| Request log | `sudo tail -f /srv/lobsters/log/action.log` |
| Rails console | `sudo /srv/lobsters/script/production-run rails console` |
| Submit a story | `sudo /srv/lobsters/script/production-run script/submit_story.rb --help` |

To reset a forgotten password without email, open the Rails console and run:

```ruby
User.find_by!(username: "alice").update!(password: "NEW PASSWORD", password_confirmation: "NEW PASSWORD")
```

## When something's wrong

"Bad gateway" means Caddy is running but the app isn't answering it.
`script/diagnose` checks the machine, install, services, logs, and database, and ends with the likely causes.
Run it from a clone on your own computer, so the server doesn't need the latest version:

```bash
ssh USER@SERVER 'sudo bash -s' < script/diagnose | tee diagnose.txt
```

If sudo asks for a password on your server, copy the script there and run it with `sudo bash diagnose`.

It doesn't change settings or restart anything.
It hides passwords, keys, email addresses, and public IP addresses, but look over the output before you share it.

## What's installed

| | |
| --- | --- |
| `/srv/lobsters` | the app; its databases are in `storage` |
| `/opt/ruby-VERSION` | Ruby |
| `/etc/lobsters/env` | settings and secrets |
| `/etc/caddy/Caddyfile` | web server config, overwritten by `script/set-domain` |
| `lobsters-web`, `lobsters-jobs` | services for the site and its background jobs, run as the `lobsters` user |
| `lobsters-backup.timer`, `lobsters-expire-cache.timer` | nightly backup, and clearing old cached pages |

Ubuntu installs its own security updates automatically.
Caddy comes from its own repository, so update it with `sudo apt-get update && sudo apt-get install caddy`.

Not included: receiving email, posting to Mastodon, and the bot filtering that lobste.rs uses.
