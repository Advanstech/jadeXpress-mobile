# JadeXpress Mobile

Flutter app (Android + iOS) for owners and managers: approvals, dashboard, sales
and branch switching against the same JadeXpress API as the web POS and
storefront.

**The full contract lives in [`../MOBILE.md`](../MOBILE.md)** — architecture,
endpoint map, role matrix, payment-rail behaviour, build and release steps.

Quick start:

```bash
flutter pub get
flutter run                                                    # emulator → 10.0.2.2:3001
flutter run --dart-define=API_BASE_URL=https://jadexpress-api-production.up.railway.app/api/v1
flutter analyze && flutter test
```

Sign in with a staff email and password (not the till PIN). Cashiers keep using
the POS; this app is for the people who approve.
