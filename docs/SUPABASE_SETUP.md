# Setting Up Google & Spotify Sign-In (Supabase Broker)

Melodia uses **your own backend** as the single authority for user accounts, sessions, playlists, history, and downloads. **Supabase Auth** is used **only as a short-lived login broker** for "Continue with Google" and "Continue with Spotify":

1. The app opens Google or Spotify sign-in through Supabase.
2. Supabase returns a short-lived access token to the app.
3. The app sends that token **once** to `POST /auth/oauth/exchange` on your Melodia backend.
4. Your backend verifies the token signature and issues Melodia's own access & refresh tokens.
5. The app immediately discards the Supabase session. No music data is ever stored in Supabase.

---

## Current Official Terms & Requirements (Verified 2026-11-29)

| Service | Key Rules, Limits & Technical Notes |
|---|---|
| **Supabase Auth** | • Supports asymmetric JWT signing (`RS256`, `ES256`, etc.) via JWKS at `https://<project-ref>.supabase.co/auth/v1/.well-known/jwks.json`, as well as legacy `HS256` shared secrets.<br>• Access token `iss` is `https://<project-ref>.supabase.co/auth/v1` and `aud` is `authenticated`.<br>• **Free Tier pausing:** Free-tier Supabase projects automatically **pause after 7 days of inactivity**, taking Auth and JWKS offline until manually unpaused in the dashboard. |
| **Spotify Developer** | • **Development Mode limit:** Capped at **5 allowlisted users** (added manually by email under *Dashboard > Settings > Users and Access*).<br>• App owner must have an active **Spotify Premium** account.<br>• **Extended Quota Mode:** Requires a formal application and strict compliance with Spotify Design & Branding Guidelines. |
| **Google Cloud (Auth Platform)** | • **Testing Mode:** Allows up to **100 test users** without Google app verification (note: testing-mode refresh tokens expire after 7 days).<br>• **Production Mode:** Requires Google verification for sensitive/restricted scopes or displaying custom branding/logo on the consent screen; app naming must not impersonate Google products. |

---

## Step-by-Step Setup Guide

1. **Create a Supabase project**
   - Sign in at [supabase.com](https://supabase.com), create a new project, and note your **Project URL** (`https://<project-ref>.supabase.co`) and **Publishable / Anon Key** under *Project Settings > API*.
   - **Never** copy or share the `service_role` secret key with the app or server `.env`.

2. **Configure Redirect URLs in Supabase**
   - Go to *Authentication > URL Configuration > Redirect URLs* and add:
     - Mobile (Android/iOS): `app.melodia.melodia://login-callback`
     - Web (local dev): `http://localhost:8611/auth/callback`
     - Web (production): `https://your-web-domain.example/auth/callback`

3. **Create a Google OAuth Client**
   - Open [Google Cloud Console](https://console.cloud.google.com/) > *Google Auth Platform* (or *APIs & Services > Credentials*).
   - Configure the OAuth consent screen (External, Testing Mode initially, add your test users' Gmail addresses).
   - Create an **OAuth 2.0 Client ID** (*Web application*).
   - Add Supabase's callback URL as an **Authorized redirect URI**: `https://<project-ref>.supabase.co/auth/v1/callback`.
   - Copy the Client ID and Client Secret into **Supabase > Authentication > Providers > Google** and enable Google.

4. **Create a Spotify App**
   - Open the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) and click **Create app**.
   - Add Redirect URI: `https://<project-ref>.supabase.co/auth/v1/callback`.
   - Under *Settings > Users and Access*, add up to 5 Spotify account emails for Development Mode.
   - Copy the Client ID and Client Secret into **Supabase > Authentication > Providers > Spotify** and enable Spotify.

5. **Configure Your Melodia Backend (`backend/.env`)**
   - Set:
     ```env
     SUPABASE_URL=https://<project-ref>.supabase.co
     OAUTH_PROVIDERS=google,spotify
     ```
   - Only if your Supabase project still uses the legacy symmetric HS256 JWT secret, also set `SUPABASE_JWT_SECRET`. Modern Supabase projects use asymmetric JWKS automatically.

6. **Configure Your Flutter Client (`client/dart_defines.json`)**
   - Copy `client/dart_defines.example.json` to `client/dart_defines.json` (gitignored) and set:
     ```json
     {
       "API_URL": "https://music-api.example.com",
       "SUPABASE_URL": "https://<project-ref>.supabase.co",
       "SUPABASE_ANON_KEY": "your-public-anon-or-publishable-key"
     }
     ```

7. **Run Without OAuth (Email/Password Only)**
   - Leave `OAUTH_PROVIDERS=` empty on the backend and omit `SUPABASE_URL`/`SUPABASE_ANON_KEY` on the client. The app will automatically hide Google/Spotify buttons and use email + password accounts only.
