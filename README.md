# Flutter + Supabase Web3 login (Sign in with Ethereum) + Prisma

```
.
├── prisma/schema.prisma      Prisma schema (tables: profiles, notes)
├── supabase/setup.sql        Trigger, grants and wallet-only RLS (run after db push)
├── supabase/verify.sql       Audit queries to prove nothing is open to anon/guests
├── supabase/config.auth.toml.example   Same auth settings for Supabase CLI users
├── package.json / .env.example   Prisma tooling and DB connection strings
├── lib/                      Flutter app (WalletConnect via Reown AppKit)
└── test/                     SIWE unit tests
```

**How login works:** the app connects a wallet (Reown AppKit / WalletConnect),
builds an EIP-4361 message, the wallet signs it with `personal_sign`, and
`supabase.auth.signInWithWeb3(chain: Web3Chain.ethereum, ...)` verifies it and
returns a normal Supabase session.

## 1. Supabase dashboard (wallet-only, no guests)

Authentication -> Sign In / Providers:

1. **Web3 Wallet**: enable, with **Ethereum** on (Solana off).
2. **Email** and **Phone**: disable both.
3. **Allow anonymous sign-ins**: keep **OFF**. This is the "guest user" switch.
4. **Allow manual linking**: keep **OFF**, so nobody can attach an email or
   social identity to a wallet account.
5. Disable every social provider you are not using.
6. Leave **Allow new users to sign up** ON (wallets create their account on
   first sign-in), but Web3 is now the only way in.

Authentication -> URL Configuration: set the **Site URL** (or add a Redirect
URL) to a URL you control, e.g. `https://example.com`. The `domain` and `uri`
inside the signed message must match it, so use the same values for
`SIWE_DOMAIN` and `SIWE_URI` below.

Authentication -> Rate Limits: keep the Web3 sign-in limit low (default 30 per
5 minutes per IP). Consider enabling **CAPTCHA** too: wallet accounts are free
to create, so bots can mass-register. (`signInWithWeb3` accepts a
`captchaToken` if you add a captcha widget to the login screen.)

CLI users: merge `supabase/config.auth.toml.example` into `supabase/config.toml`.

### How "no anonymous users" is enforced, in layers

| Layer | What it does |
| --- | --- |
| Dashboard | Anonymous sign-ins, email, phone and linking are off, so only Web3 can create a user |
| Database role | `anon` has zero privileges on `public` (existing and future tables) |
| Row Level Security | A restrictive policy on every table requires `is_wallet_user()` (not anonymous, provider is `web3`), AND-ed with all other policies |
| Functions | `handle_new_user()` cannot be called over the API |
| Flutter app | Any session that is not a wallet session is signed out, and so is a session whose wallet account no longer matches the connected wallet |

Remember: **every new table needs RLS plus its own "wallet users only"
restrictive policy** (copy the block in `setup.sql`). Run
`supabase/verify.sql` after setup and after each schema change.

## 2. Push the schema with Prisma

```bash
cp .env.example .env     # fill in DATABASE_URL and DIRECT_URL
npm install
npm run db:push          # creates public.profiles and public.notes
```

- `DATABASE_URL`: pooled connection (port 6543, `?pgbouncer=true`).
- `DIRECT_URL`: session/direct connection (port 5432). `db push` uses this one.
- Get both from Supabase dashboard -> **Connect** -> ORMs -> Prisma.

Then open the Supabase **SQL editor**, run `supabase/setup.sql`, then
`supabase/verify.sql` and check the expected results in its comments. Setup adds
the auth trigger (auto-creates a profile and copies the wallet address), handle
rules, grants and the wallet-only Row Level Security, none of which Prisma
manages.

> Re-running `db push` after schema changes is safe. Never model the `auth`
> schema in Prisma.

## 3. Reown (WalletConnect) project ID

Create a free project at https://dashboard.reown.com, copy the **Project ID**,
and register your app's bundle ID / package name there.

## 4. Run the Flutter app

```bash
flutter create . --platforms=android,ios     # generates platform folders;
                                             # existing lib/ and pubspec.yaml are kept
flutter pub get
cp dart_defines.example.json dart_defines.json   # fill in the values
flutter run --dart-define-from-file=dart_defines.json
```

Use a real device or emulator with a wallet app installed (MetaMask, Rainbow,
Trust...). Tap **Connect wallet**, pick the wallet, then **Sign in with Ethereum**.

### Platform setup (required for wallet deep links)

**Android** `android/app/src/main/AndroidManifest.xml`:

```xml
<manifest ...>
  <uses-permission android:name="android.permission.INTERNET"/>
  <queries>
    <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent>
    <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="wc"/></intent>
  </queries>
  <application ...>
    <activity ...>
      <!-- add inside the existing MainActivity -->
      <intent-filter>
        <action android:name="android.intent.action.VIEW"/>
        <category android:name="android.intent.category.DEFAULT"/>
        <category android:name="android.intent.category.BROWSABLE"/>
        <data android:scheme="web3supabase"/>
      </intent-filter>
```

Also set `minSdk` to at least 23 in `android/app/build.gradle(.kts)`.

**iOS** `ios/Runner/Info.plist` (and iOS deployment target 13.0+):

```xml
<key>CFBundleURLTypes</key>
<array><dict>
  <key>CFBundleURLSchemes</key><array><string>web3supabase</string></array>
</dict></array>
<key>LSApplicationQueriesSchemes</key>
<array>
  <string>metamask</string>
  <string>trust</string>
  <string>rainbow</string>
  <string>cbwallet</string>
  <string>wc</string>
</array>
```

## Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| `invalid ... domain` / `uri` error from Supabase | `SIWE_DOMAIN` / `SIWE_URI` do not match your Site URL / Redirect URLs |
| `web3_provider_disabled` | Web3 Wallet / Ethereum not enabled in the dashboard |
| Message rejected | Address must be EIP-55 checksummed and the message layout must not change |
| `profiles.wallet_address` is null | Check `auth.users.raw_user_meta_data` for the real key and adjust the trigger in `setup.sql` |
| Notes / profile calls return permission errors | `supabase/setup.sql` was not run, or was run before `db push` |
| Every wallet user is denied right after login | `is_wallet_user()` expects `"web3"` in the JWT `app_metadata.providers`. Run `select raw_app_meta_data from auth.users;` and adjust the function if the provider name differs |
| Signed out right after login | Connected wallet account differs from the account that signed, or the user is not a wallet user |

## Notes

- Prisma is pinned to v6 (`datasource` with `url` / `directUrl` in the schema).
  Prisma 7 moves connection settings into `prisma.config.ts`.
- The Flutter code was written against `reown_appkit` and `supabase_flutter`
  as documented, but AppKit's API changes between releases. If a call does not
  compile, check the AppKit Flutter docs for the current name.
- `wallet_address` and `chain` are server-managed: clients can only update
  `username` and `avatar_url`. Handles are lowercase `a-z0-9_`, 3 to 15 chars.
- Profiles are readable by every signed-in wallet user (needed for a social
  app), which also exposes wallet addresses to them. They are public on-chain
  anyway, but if you want to hide them, move the address to a private table.
- Prisma `db push` can drop indexes and objects it does not know about, so keep
  triggers, policies and check constraints in `setup.sql` (Prisma leaves those
  alone) and avoid hand-made indexes: declare them in `schema.prisma`.
- Session tokens persist on the device. Signing out also disconnects the wallet.
