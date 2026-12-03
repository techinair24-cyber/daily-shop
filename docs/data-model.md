# Daily Shop Data Model

## Core Collections

### `users`

- `id`
- `name`
- `email`
- `phone`
- `role` (`customer`, `admin`, `super_admin`)
- `photoUrl`
- `createdAt`
- `lastLoginAt`

### `addresses`

- `id`
- `userId`
- `fullName`
- `phone`
- `line1`
- `line2`
- `landmark`
- `city`
- `state`
- `pincode`
- `country`
- `isDefault`

### `categories`

- `id`
- `name`
- `slug`
- `imageUrl`
- `parentId`
- `sortOrder`
- `isActive`

### `products`

- `id`
- `name`
- `slug`
- `description`
- `categoryIds`
- `brand`
- `tags`
- `basePrice`
- `salePrice`
- `currency`
- `imageUrls`
- `variantSummary`
- `ratingAverage`
- `ratingCount`
- `isActive`
- `createdAt`
- `updatedAt`

### `productVariants`

- `id`
- `productId`
- `sku`
- `size`
- `color`
- `variantName`
- `mrp`
- `salePrice`
- `stockQty`
- `weight`
- `isActive`

### `wishlists`

- `userId`
- `productIds`
- `updatedAt`

### `cartItems`

- `id`
- `userId`
- `productId`
- `variantId`
- `quantity`
- `priceSnapshot`
- `addedAt`

### `orders`

- `id`
- `orderNumber`
- `userId`
- `items`
- `subtotal`
- `discountAmount`
- `deliveryCharge`
- `taxAmount`
- `grandTotal`
- `paymentMethod`
- `paymentStatus`
- `orderStatus`
- `shippingAddress`
- `deliveryPincode`
- `trackingDetails`
- `cancelRequest`
- `returnRequest`
- `invoiceNumber`
- `createdAt`
- `updatedAt`

### `coupons`

- `id`
- `code`
- `discountType`
- `discountValue`
- `minimumOrderAmount`
- `startAt`
- `endAt`
- `usageLimit`
- `isActive`

### `reviews`

- `id`
- `productId`
- `userId`
- `orderId`
- `rating`
- `comment`
- `images`
- `status`
- `createdAt`

### `banners`

- `id`
- `title`
- `imageUrl`
- `redirectType`
- `redirectValue`
- `sortOrder`
- `isActive`

### `pincodes`

- `id`
- `pincode`
- `isServiceable`
- `codAvailable`
- `estimatedDays`

### `settings`

- `id`
- `storeName`
- `supportEmail`
- `supportPhone`
- `supportWhatsapp`
- `gstNumber`
- `returnPolicy`
- `shippingPolicy`

## Notes

- Keep product variants in a separate collection if catalog size is high.
- Store order item snapshots so old orders remain correct even if product prices change.
- Restrict admin actions using `role` on the user profile.
