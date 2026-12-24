# Project Summary

## Overview
This is a Flutter-based seller app (VPN Exues Pvt seller phase) for managing seller onboarding, profile, products, orders, wallet, and verification workflows.

## Main Features
- **Seller authentication/login**: Phone number login with OTP verification.
- **Onboarding/profile setup**: Seller profile, business/farm details, location, and bank details.
- **KYC verification**: Upload/view/replace verification documents (country-aware: India uses Aadhaar/PAN, Sri Lanka uses NIC/TIN, plus farm/business proof).
- **Product management**: Add, edit, and manage seller products.
- **Orders**: View/manage seller orders and order details.
- **Wallet/transactions**: View available balance and transaction-related information.
- **Notifications/help/settings**: Seller support screens, settings, and notifications.

## Tech/Structure
- Flutter app (`lib/` Dart source)
- Localization via `lib/l10n/app_strings.dart` and per-language files in `lib/l10n/translations/`
- Supabase/Firebase/Cloudinary integrations used by app services (depending on configured credentials)

## Current Branch Context
- Working branch in this workspace: `amila`
