# Daily Shop MVP Plan

## Product Summary

- Store type: Single-store
- Audience: India only
- Launch platform: Android
- Later platform: iPhone
- Admin access: web first, mobile admin later
- Initial catalog: large product catalog across fashion, essentials, gifts, sports, toys, home, beauty, accessories

## MVP Scope

### Customer App

- Login with mobile OTP, email/password, and Google
- Home page with banners, featured categories, featured products
- Category browsing and product search
- Product detail page with size, color, variant, stock, rating, review, and delivery estimate
- Cart and wishlist
- Address book
- Pincode-based delivery validation
- Checkout with Razorpay and COD
- Order placement and order history
- Cancel request and return request
- Ratings and reviews
- Coupon code support
- Push notifications
- WhatsApp support button

### Admin Panel

- Dashboard with orders, sales, low-stock summary
- Category management
- Product management with variants, images, inventory, pricing, discounts
- Coupon management
- Order management with status updates
- Return/cancel approval
- Banner management
- User review moderation

## Phase 2 Scope

- iPhone app
- Dedicated admin mobile app
- Courier API automation
- Referral program
- Loyalty wallet
- Rich analytics
- Advanced recommendation engine

## Delivery Plan For 15 Days

### Days 1-3

- Finalize UI style, brand assets, package IDs, Firebase setup
- Create app and admin project scaffolds
- Configure auth, environment management, and base navigation

### Days 4-7

- Build categories, product listing, product detail, variants, cart, wishlist
- Upload and validate product catalog structure

### Days 8-10

- Build checkout, Razorpay, COD, address book, pincode check, order placement
- Create admin product and order management

### Days 11-13

- Add returns, cancel requests, coupons, notifications, reviews, WhatsApp support
- Add inventory and banner management

### Days 14-15

- QA, fix critical issues, create release build, and test the APK

## Important Constraints

- A full marketplace-scale feature set is not realistic in 15 days with a basic budget.
- Admin web should be version 1. Admin mobile should follow after launch.
- UPI apps such as GPay and PhonePe should be handled through Razorpay UPI flows in MVP.
- Manual shipping is safest for version 1 unless Shiprocket or Delhivery API onboarding is already complete.
