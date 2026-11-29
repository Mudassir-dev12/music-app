# Account Management & Registration Guide (VPS)

Melodia uses email and password accounts stored directly on your own VPS backend. There is no external auth provider or email-sending service yet.

---

## 1. Create a User or Reset a Password on the VPS

Run the CLI tool as the `melodia` user inside `/var/www/music-app/backend`:

```bash
# Create a new user (prompts interactively for password)
cd /var/www/music-app/backend && sudo -u melodia .venv/bin/python -m app.tools.create_user --email EMAIL

# Reset an existing user's password (prompts interactively for new password)
cd /var/www/music-app/backend && sudo -u melodia .venv/bin/python -m app.tools.create_user --email EMAIL --reset-password
```

*(Note: Because Melodia does not send password-reset emails yet, users who forget their password should ask the server owner to run `--reset-password`.)*

---

## 2. Registration Controls (`backend/.env`)

Control who can create accounts via the sign-up screen in `backend/.env` (or `/etc/melodia/backend.env` on the VPS):

```env
# Allow new accounts to be created via /auth/register (true or false)
ALLOW_REGISTRATION=true

# Optional: require an invite code during sign-up (leave empty for open sign-up)
REGISTRATION_INVITE_CODE=

# Optional: maximum total number of users allowed (0 = unlimited)
MAX_USERS=0
```

Restart the backend service after editing `.env` so changes take effect.

---

## 3. Deploying Backend Updates

Use `deploy/deploy.sh` on the VPS to pull updates safely:

```bash
sudo bash deploy/deploy.sh
```

`deploy/deploy.sh` automatically backs up the SQLite database first and runs `alembic upgrade head` to apply database migrations before restarting the API service.
