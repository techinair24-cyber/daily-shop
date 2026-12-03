"use client";

import {
  startTransition,
  useDeferredValue,
  useEffect,
  useRef,
  useState,
  type ChangeEvent,
  type DragEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import {
  AlertCircle,
  BadgeCheck,
  Box,
  ExternalLink,
  LoaderCircle,
  LogOut,
  Mail,
  PackagePlus,
  PencilLine,
  Phone,
  QrCode,
  RefreshCcw,
  Save,
  Search,
  ShieldCheck,
  Sparkles,
  Trash2,
  Truck,
  UserRound,
  Users,
} from "lucide-react";
import {
  collection,
  deleteDoc,
  doc,
  onSnapshot,
  serverTimestamp,
  setDoc,
  updateDoc,
  type DocumentData,
  type QueryDocumentSnapshot,
} from "firebase/firestore";
import {
  createUserWithEmailAndPassword,
  onAuthStateChanged,
  sendPasswordResetEmail,
  signInWithEmailAndPassword,
  signInWithPopup,
  signOut,
  type User,
} from "firebase/auth";
import {
  getDownloadURL,
  ref as storageRef,
  uploadBytesResumable,
  type StorageReference,
  type UploadMetadata,
} from "firebase/storage";

import {
  auth,
  configuredAdminEmails,
  db,
  firebaseConfigReady,
  googleProvider,
  missingFirebaseEnvKeys,
  storage,
} from "@/lib/firebase-client";

type Notice = {
  type: "success" | "error";
  message: string;
};

type AdminRole = "customer" | "admin" | "super_admin";

type AdminProfile = {
  uid: string;
  name: string;
  email: string;
  phone: string;
  role: AdminRole;
  photoUrl: string;
  createdAt: Date | null;
  lastLoginAt: Date | null;
};

type CustomerUserRecord = {
  uid: string;
  name: string;
  email: string;
  phone: string;
  role: string;
  provider: string;
  photoUrl: string;
  createdAt: Date | null;
  lastLoginAt: Date | null;
  updatedAt: Date | null;
};

type ProductVariantRecord = {
  size: string;
  colorName: string;
  price: number;
  salePrice: number;
  mrp: number;
  basePrice: number;
  stockQuantity: number;
};

type ProductRecord = {
  id: string;
  name: string;
  slug: string;
  description: string;
  categoryId: string;
  categoryLabel: string;
  categoryIds: string[];
  subCategory: string;
  brand: string;
  sku: string;
  tags: string[];
  basePrice: number;
  salePrice: number;
  discountPercent: number;
  currency: string;
  imageUrls: string[];
  colors: string[];
  colorHexes: string[];
  colorOptions: ProductColorOption[];
  sizes: string[];
  stockQuantity: number;
  variants: ProductVariantRecord[];
  saleAlert: string;
  saleEndsAt: string;
  variantSummary: string;
  ratingAverage: number;
  ratingCount: number;
  isActive: boolean;
  isFeatured: boolean;
  createdAt: Date | null;
  updatedAt: Date | null;
};

type ProductFormState = {
  name: string;
  slug: string;
  description: string;
  categoryId: string;
  categoryIds: string;
  subCategory: string;
  brand: string;
  sku: string;
  tags: string;
  basePrice: string;
  salePrice: string;
  colors: string;
  sizes: string;
  stockQuantity: string;
  saleAlert: string;
  saleEndsAt: string;
  currency: string;
  imageUrls: string;
  variantRows: string;
  variantSummary: string;
  isActive: boolean;
  isFeatured: boolean;
};

type ProductColorOption = {
  name: string;
  hex: string;
};

type OrderTrackingRecord = {
  courierPartner: string;
  trackingNumber: string;
  trackingUrl: string;
  courierStatus: string;
  statusNote: string;
  lastUpdatedAt: Date | null;
};

type OrderRecord = {
  id: string;
  userId: string;
  orderNumber: string;
  customerName: string;
  customerEmail: string;
  customerPhone: string;
  itemSummary: string;
  itemCount: number;
  grandTotal: number;
  paymentMethod: string;
  paymentStatus: string;
  paymentRecord: Record<string, unknown>;
  orderStatus: string;
  deliveryPincode: string;
  tracking: OrderTrackingRecord;
  createdAt: Date | null;
  updatedAt: Date | null;
};

type OrderTrackingDraft = {
  courierPartner: string;
  trackingNumber: string;
  trackingUrl: string;
  courierStatus: string;
  statusNote: string;
};

type OrderNotificationPayload = {
  title: string;
  body: string;
  data?: Record<string, string | number | boolean | null | undefined>;
};

type OrderNotificationResult = {
  sent: boolean;
  message?: string;
  error?: string;
  successCount?: number;
};

type OrderNotificationApiResponse = {
  sent?: boolean;
  message?: string;
  error?: string;
  successCount?: number;
};

type ProductSaveApiResponse = {
  productId?: string;
  error?: string;
};

type ProductListApiResponse = {
  products?: Array<Record<string, unknown> & { id: string }>;
  error?: string;
};

type CommerceSettings = {
  shippingCharge: number;
  freeShippingMinimum: number;
  codFee: number;
  paymentServerUrl: string;
  upiQrEnabled: boolean;
  upiQrImageUrl: string;
  upiId: string;
  upiPayeeName: string;
  currency: string;
  updatedAt: Date | null;
  updatedBy: string;
};

type CommerceSettingsFormState = {
  shippingCharge: string;
  freeShippingMinimum: string;
  codFee: string;
  paymentServerUrl: string;
  upiQrEnabled: boolean;
  upiQrImageUrl: string;
  upiId: string;
  upiPayeeName: string;
};

const supportEmail =
  process.env.NEXT_PUBLIC_SUPPORT_EMAIL ?? "dailyshop2418@gmail.com";
const supportPhone = process.env.NEXT_PUBLIC_SUPPORT_PHONE ?? "8310808011";
const firebaseStorageBucket =
  process.env.NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET ?? "";
const adminProfileSyncTimeoutMs = 8_000;
const commerceSettingsSaveTimeoutMs = 15_000;
const productSaveTimeoutMs = 25_000;
const productLoadTimeoutMs = 20_000;
const defaultPaymentServerUrl =
  "https://asia-south1-daily-shop-11fe0.cloudfunctions.net/api";

const defaultCommerceSettings: CommerceSettings = {
  shippingCharge: 49,
  freeShippingMinimum: 799,
  codFee: 0,
  paymentServerUrl: defaultPaymentServerUrl,
  upiQrEnabled: false,
  upiQrImageUrl: "",
  upiId: "",
  upiPayeeName: "Daily Shop",
  currency: "INR",
  updatedAt: null,
  updatedBy: "",
};

const productCategoryOptions = [
  { id: "mens-wear", label: "Mens Wear" },
  { id: "mens-footwear", label: "Mens Footwear" },
  { id: "mens-essential", label: "Mens Essential" },
  { id: "womens-wear", label: "Womens Wear" },
  { id: "womens-footwear", label: "Womens Footwear" },
  { id: "womens-essential", label: "Womens Essential" },
  { id: "kids", label: "Kids" },
  { id: "gifts", label: "Gifts" },
  { id: "anime-figures", label: "Anime Figures" },
  { id: "sports", label: "Sports" },
  { id: "toys", label: "Toys" },
  { id: "home-essentials", label: "Home Essentials" },
  { id: "beauty", label: "Beauty" },
  { id: "backpacks", label: "Backpacks" },
  { id: "watches", label: "Watches" },
  { id: "mobile-covers", label: "Mobile Covers" },
  { id: "sujas-pickles", label: "Sujas Pickles" },
] as const;

function createEmptyProductForm(): ProductFormState {
  return {
    name: "",
    slug: "",
    description: "",
    categoryId: productCategoryOptions[0].id,
    categoryIds: "",
    subCategory: "",
    brand: "",
    sku: "",
    tags: "",
    basePrice: "",
    salePrice: "",
    colors: "",
    sizes: "",
    stockQuantity: "",
    saleAlert: "",
    saleEndsAt: "",
    currency: "INR",
    imageUrls: "",
    variantRows: "",
    variantSummary: "",
    isActive: true,
    isFeatured: false,
  };
}

function slugify(value: string) {
  return value
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

function splitCsv(value: string) {
  return value
    .split(",")
    .map((entry) => entry.trim())
    .filter(Boolean);
}

const knownProductColorHexes: Record<string, string> = {
  black: "#111827",
  white: "#FFFFFF",
  grey: "#6B7280",
  gray: "#6B7280",
  blue: "#2563EB",
  "sky blue": "#38BDF8",
  navy: "#1E3A8A",
  green: "#15803D",
  "dark green": "#166534",
  "light green": "#86EFAC",
  olive: "#64733E",
  orange: "#F97316",
  red: "#DC2626",
  maroon: "#7F1D1D",
  pink: "#DB2777",
  purple: "#7C3AED",
  yellow: "#EAB308",
  mustard: "#CA8A04",
  brown: "#92400E",
  beige: "#E7D8BE",
  cream: "#FEF3C7",
  "off white": "#FAF7EF",
  gold: "#D97706",
  silver: "#CBD5E1",
};

const quickProductColors: ProductColorOption[] = [
  { name: "Black", hex: "#111827" },
  { name: "White", hex: "#FFFFFF" },
  { name: "Blue", hex: "#2563EB" },
  { name: "Green", hex: "#15803D" },
  { name: "Dark Green", hex: "#166534" },
  { name: "Orange", hex: "#F97316" },
  { name: "Red", hex: "#DC2626" },
  { name: "Maroon", hex: "#7F1D1D" },
];

function normalizeHexColor(value: string) {
  const match = value.trim().match(/(?:#|0x)?([0-9a-fA-F]{6}|[0-9a-fA-F]{8})/);
  if (!match) {
    return "";
  }

  return `#${match[1].slice(-6).toUpperCase()}`;
}

function normalizeColorName(value: string) {
  const cleaned = value
    .replace(/(?:#|0x)?[0-9a-fA-F]{6,8}/g, " ")
    .replace(/[|:=]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();

  if (!cleaned) {
    return "";
  }

  return cleaned
    .split(" ")
    .map((part) =>
      part.length <= 2 && part === part.toUpperCase()
        ? part
        : `${part.charAt(0).toUpperCase()}${part.slice(1).toLowerCase()}`,
    )
    .join(" ");
}

function colorNameKey(value: string) {
  return value
    .trim()
    .toLowerCase()
    .replace(/[-_]+/g, " ")
    .replace(/\s+/g, " ");
}

function parseProductColorToken(value: string): ProductColorOption | null {
  const raw = value.trim();
  if (!raw) {
    return null;
  }

  const hex = normalizeHexColor(raw);
  const name =
    normalizeColorName(raw) ||
    quickProductColors.find(
      (option) => option.hex.toLowerCase() === hex.toLowerCase(),
    )?.name ||
    hex;

  if (!name) {
    return null;
  }

  return {
    name,
    hex: hex || knownProductColorHexes[colorNameKey(name)] || "",
  };
}

function uniqueColorOptions(options: ProductColorOption[]) {
  const seen = new Set<string>();

  return options.filter((option) => {
    const key = `${colorNameKey(option.name)}|${option.hex.toLowerCase()}`;
    if (seen.has(key)) {
      return false;
    }

    seen.add(key);
    return true;
  });
}

function parseProductColorOptions(value: string) {
  return uniqueColorOptions(
    splitCsv(value)
      .map(parseProductColorToken)
      .filter((option): option is ProductColorOption => option !== null),
  );
}

function formatProductColorOption(option: ProductColorOption) {
  if (!option.hex || option.name === option.hex) {
    return option.name;
  }

  return `${option.name} ${option.hex}`;
}

function appendProductColorToken(
  currentValue: string,
  option: ProductColorOption,
) {
  const currentOptions = parseProductColorOptions(currentValue);
  const exists = currentOptions.some(
    (current) =>
      colorNameKey(current.name) === colorNameKey(option.name) ||
      (current.hex &&
        option.hex &&
        current.hex.toLowerCase() === option.hex.toLowerCase()),
  );

  if (exists) {
    return currentValue;
  }

  return [...currentOptions, option].map(formatProductColorOption).join(", ");
}

function uniqueStrings(values: string[]) {
  return Array.from(
    new Set(values.map((value) => value.trim()).filter(Boolean)),
  );
}

function resolveProductCategoryLabel(categoryId: string) {
  const normalized = categoryId.trim().toLowerCase();
  const option = productCategoryOptions.find(
    (category) => category.id === normalized,
  );

  if (option) {
    return option.label;
  }

  const cleaned = normalized.replace(/[-_]+/g, " ").trim();
  if (!cleaned) {
    return "General";
  }

  return cleaned
    .split(" ")
    .filter(Boolean)
    .map((part) => `${part[0]?.toUpperCase() ?? ""}${part.slice(1)}`)
    .join(" ");
}

function parseOptionalInteger(value: string) {
  const trimmed = value.replace(/,/g, "").trim();
  if (!trimmed) {
    return 0;
  }

  const parsed = Number(trimmed);
  return Number.isInteger(parsed) ? parsed : Number.NaN;
}

function calculateDiscountPercent(basePrice: number, salePrice: number) {
  if (!Number.isFinite(basePrice) || basePrice <= 0 || salePrice >= basePrice) {
    return 0;
  }

  return Math.round(((basePrice - salePrice) / basePrice) * 100);
}

function buildProductSearchKeywords(values: string[]) {
  return uniqueStrings(
    values
      .flatMap((value) => value.split(/[^a-zA-Z0-9]+/))
      .map((value) => value.toLowerCase())
      .filter((value) => value.length > 1),
  );
}

function buildProductImageFields(imageUrls: string[]) {
  return {
    imageUrls,
    images: imageUrls,
    imageUrl: imageUrls[0] ?? "",
  };
}

function buildProductVisibilityFields(isActive: boolean) {
  return {
    isActive,
    active: isActive,
    isPublished: isActive,
    published: isActive,
    status: isActive ? "active" : "draft",
    visibility: isActive ? "public" : "draft",
  };
}

function parseMoney(value: string) {
  const parsed = Number(value.replace(/,/g, "").trim());
  return Number.isFinite(parsed) ? parsed : Number.NaN;
}

function readString(value: unknown, fallback = "") {
  return typeof value === "string" ? value : fallback;
}

function readNumber(value: unknown, fallback = 0) {
  if (typeof value === "number" && Number.isFinite(value)) {
    return value;
  }

  if (typeof value === "string") {
    const parsed = Number(value);
    if (Number.isFinite(parsed)) {
      return parsed;
    }
  }

  return fallback;
}

function readRecord(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    return {};
  }

  return value as Record<string, unknown>;
}

function parseCommerceSettings(
  data: Record<string, unknown>,
): CommerceSettings {
  return {
    shippingCharge: readNumber(
      data.shippingCharge,
      defaultCommerceSettings.shippingCharge,
    ),
    freeShippingMinimum: readNumber(
      data.freeShippingMinimum,
      defaultCommerceSettings.freeShippingMinimum,
    ),
    codFee: readNumber(data.codFee, defaultCommerceSettings.codFee),
    paymentServerUrl: normalizeSavedPaymentServerUrl(data.paymentServerUrl),
    upiQrEnabled: readBoolean(
      data.upiQrEnabled,
      defaultCommerceSettings.upiQrEnabled,
    ),
    upiQrImageUrl:
      readString(data.upiQrImageUrl, defaultCommerceSettings.upiQrImageUrl)
        .trim() || defaultCommerceSettings.upiQrImageUrl,
    upiId:
      readString(data.upiId, defaultCommerceSettings.upiId).trim() ||
      defaultCommerceSettings.upiId,
    upiPayeeName:
      readString(data.upiPayeeName, defaultCommerceSettings.upiPayeeName)
        .trim() || defaultCommerceSettings.upiPayeeName,
    currency: readString(data.currency, defaultCommerceSettings.currency),
    updatedAt: toDateValue(data.updatedAt),
    updatedBy: readString(data.updatedBy),
  };
}

function createCommerceSettingsForm(
  settings: CommerceSettings = defaultCommerceSettings,
): CommerceSettingsFormState {
  return {
    shippingCharge: String(settings.shippingCharge),
    freeShippingMinimum: String(settings.freeShippingMinimum),
    codFee: String(settings.codFee),
    paymentServerUrl: settings.paymentServerUrl,
    upiQrEnabled: settings.upiQrEnabled,
    upiQrImageUrl: settings.upiQrImageUrl,
    upiId: settings.upiId,
    upiPayeeName: settings.upiPayeeName,
  };
}

function readCurrencyInput(value: string, label: string) {
  const parsed = Number(value.replace(/,/g, "").trim());

  if (!Number.isFinite(parsed) || parsed < 0) {
    throw new Error(`${label} must be 0 or more.`);
  }

  return Math.round(parsed * 100) / 100;
}

function readUrlInput(value: string, label: string) {
  const trimmed = value.trim().replace(/\/+$/, "");

  if (!trimmed) {
    return defaultPaymentServerUrl;
  }

  try {
    const url = new URL(trimmed);
    if (url.protocol !== "https:") {
      throw new Error("must be https");
    }

    const hostname = url.hostname.toLowerCase();
    const isPrivateHost =
      hostname === "localhost" ||
      hostname === "127.0.0.1" ||
      hostname === "daily-shop-backend-xe3b.vercel.app" ||
      hostname.endsWith(".local") ||
      hostname.startsWith("192.168.") ||
      hostname.startsWith("10.") ||
      /^172\.(1[6-9]|2\d|3[0-1])\./.test(hostname);

    if (isPrivateHost) {
      throw new Error("private host");
    }

    return url.toString().replace(/\/+$/, "");
  } catch {
    throw new Error(
      `${label} must be a public HTTPS URL. Leave it blank until the Razorpay API is deployed.`,
    );
  }
}

function normalizeSavedPaymentServerUrl(value: unknown) {
  const rawValue = readString(value).trim().replace(/\/+$/, "");

  if (!rawValue) {
    return defaultPaymentServerUrl;
  }

  try {
    const url = new URL(rawValue);
    const hostname = url.hostname.toLowerCase();
    const isBlockedHost =
      url.protocol !== "https:" ||
      hostname === "localhost" ||
      hostname === "127.0.0.1" ||
      hostname === "daily-shop-backend-xe3b.vercel.app" ||
      hostname.endsWith(".local") ||
      hostname.startsWith("192.168.") ||
      hostname.startsWith("10.") ||
      /^172\.(1[6-9]|2\d|3[0-1])\./.test(hostname);

    return isBlockedHost ? defaultPaymentServerUrl : url.toString().replace(/\/+$/, "");
  } catch {
    return defaultPaymentServerUrl;
  }
}

function readBoolean(value: unknown, fallback = false) {
  return typeof value === "boolean" ? value : fallback;
}

function readStringArray(value: unknown) {
  if (Array.isArray(value)) {
    return value.filter(
      (item): item is string =>
        typeof item === "string" && item.trim().length > 0,
    );
  }

  if (typeof value === "string" && value.trim().length > 0) {
    return splitCsv(value);
  }

  return [];
}

function readProductColorOptions(data: Record<string, unknown>) {
  const explicitOptions = Array.isArray(data.colorOptions)
    ? data.colorOptions
        .map((item) => {
          if (!item || typeof item !== "object") {
            return null;
          }

          const color = item as Record<string, unknown>;
          const name = readString(
            color.name,
            readString(color.label, readString(color.color)),
          );
          const hex = normalizeHexColor(
            readString(color.hex, readString(color.value)),
          );

          return parseProductColorToken(
            [name, hex].filter(Boolean).join(" "),
          );
        })
        .filter((option): option is ProductColorOption => option !== null)
    : [];
  const colorNames = uniqueStrings([
    ...readStringArray(data.colors),
    ...readStringArray(data.colorNames),
  ]);
  const colorHexes = readStringArray(data.colorHexes);
  const pairedOptions = colorNames
    .map((name, index) =>
      parseProductColorToken(
        [name, colorHexes[index] ?? ""].filter(Boolean).join(" "),
      ),
    )
    .filter((option): option is ProductColorOption => option !== null);

  return uniqueColorOptions([...explicitOptions, ...pairedOptions]);
}

function readProductVariants(data: Record<string, unknown>) {
  const rawVariants = Array.isArray(data.variants) ? data.variants : [];

  return rawVariants
    .map((item) => {
      const variant = readRecord(item);
      const size =
        readString(
          variant.size,
          readString(variant.sizeLabel, readString(variant.name)),
        ).trim() || "Standard";
      const colorName = readString(
        variant.colorName,
        readString(variant.color),
      ).trim();
      const price = readNumber(
        variant.salePrice,
        readNumber(variant.price, readNumber(variant.variantPrice)),
      );
      const mrp = readNumber(
        variant.mrp,
        readNumber(
          variant.basePrice,
          readNumber(variant.compareAtPrice, price),
        ),
      );
      const stockQuantity = readNumber(variant.stockQuantity);

      if (!Number.isFinite(price) || price <= 0) {
        return null;
      }

      const safeMrp =
        Number.isFinite(mrp) && mrp > 0 ? Math.max(mrp, price) : price;

      return {
        size,
        colorName,
        price,
        salePrice: price,
        mrp: safeMrp,
        basePrice: safeMrp,
        stockQuantity:
          Number.isFinite(stockQuantity) && stockQuantity > 0
            ? Math.round(stockQuantity)
            : 0,
      };
    })
    .filter((variant): variant is ProductVariantRecord => variant !== null);
}

function parseProductVariantRows(value: string, fallbackMrp: number) {
  return value
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean)
    .map((line) => {
      const parts = (line.includes("|") ? line.split("|") : line.split(","))
        .map((part) => part.trim());
      const size = parts[0] ?? "";
      const secondValue = parts[1] ?? "";
      const secondAsPrice = parseMoney(secondValue);
      const hasColorColumn = !Number.isFinite(secondAsPrice);
      const colorName = hasColorColumn ? secondValue : "";
      const priceText = hasColorColumn ? (parts[2] ?? "") : secondValue;
      const mrpText = hasColorColumn ? (parts[3] ?? "") : (parts[2] ?? "");
      const stockText = hasColorColumn ? (parts[4] ?? "") : (parts[3] ?? "");
      const price = parseMoney(priceText);
      const parsedMrp = mrpText ? parseMoney(mrpText) : fallbackMrp;
      const stockQuantity = parseOptionalInteger(stockText);

      if (!size || !Number.isFinite(price) || price <= 0) {
        return null;
      }

      const safeMrp =
        Number.isFinite(parsedMrp) && parsedMrp > 0
          ? Math.max(parsedMrp, price)
          : Math.max(fallbackMrp, price);

      return {
        size,
        colorName,
        price,
        salePrice: price,
        mrp: safeMrp,
        basePrice: safeMrp,
        stockQuantity:
          Number.isFinite(stockQuantity) && stockQuantity >= 0
            ? stockQuantity
            : 0,
      };
    })
    .filter((variant): variant is ProductVariantRecord => variant !== null);
}

function formatProductVariantRows(variants: ProductVariantRecord[]) {
  return variants
    .map((variant) =>
      [
        variant.size,
        variant.colorName,
        String(variant.price),
        String(variant.mrp),
        String(variant.stockQuantity),
      ].join(" | "),
    )
    .join("\n");
}

function summarizeProductVariants(variants: ProductVariantRecord[]) {
  if (variants.length === 0) {
    return "";
  }

  const options = uniqueStrings(variants.map((variant) => variant.size));
  const colors = uniqueStrings(
    variants.map((variant) => variant.colorName).filter(Boolean),
  );
  const stock = variants.reduce(
    (sum, variant) => sum + variant.stockQuantity,
    0,
  );

  return [
    options.length ? `Options: ${options.join(", ")}` : "",
    colors.length ? `Colors: ${colors.join(", ")}` : "",
    `Stock tracked per variant${stock ? ` (${stock})` : ""}`,
  ]
    .filter(Boolean)
    .join(" | ");
}

function sanitizeStorageSegment(value: string) {
  const sanitized = value
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9._-]+/g, "-")
    .replace(/^-+|-+$/g, "");

  return sanitized || "product";
}

function buildStorageFileName(fileName: string) {
  const parts = fileName.split(".");
  const extension = parts.length > 1 ? `.${parts.pop()}` : "";
  const baseName = sanitizeStorageSegment(parts.join(".") || "image");

  return `${baseName}-${Date.now()}-${Math.random().toString(36).slice(2, 8)}${extension}`;
}

function buildOptimizedImageFileName(fileName: string) {
  const parts = fileName.split(".");
  const baseName = sanitizeStorageSegment(
    parts.length > 1 ? parts.slice(0, -1).join(".") : fileName,
  );

  return `${baseName}-optimized.jpg`;
}

function createFirebaseClientError(code: string, message: string) {
  const error = new Error(message) as Error & { code: string };
  error.code = code;
  return error;
}

async function withFirebaseTimeout<T>(
  operation: Promise<T>,
  timeoutMs: number,
  message: string,
) {
  let timeoutId: ReturnType<typeof setTimeout> | undefined;

  const timeout = new Promise<never>((_, reject) => {
    timeoutId = setTimeout(() => {
      reject(createFirebaseClientError("firebase/operation-timeout", message));
    }, timeoutMs);
  });

  try {
    return await Promise.race([operation, timeout]);
  } finally {
    if (timeoutId) {
      clearTimeout(timeoutId);
    }
  }
}

async function assertFirebaseStorageBucketReady() {
  const bucket = firebaseStorageBucket.trim();

  if (!bucket || typeof fetch !== "function") {
    return;
  }

  const bucketProbeUrl = `https://firebasestorage.googleapis.com/v0/b/${encodeURIComponent(bucket)}/o?maxResults=1`;

  try {
    const response = await fetch(bucketProbeUrl, {
      cache: "no-store",
      method: "GET",
    });

    if (response.status === 404) {
      throw createFirebaseClientError(
        "storage/bucket-not-found",
        "Firebase Storage bucket is not enabled for this project.",
      );
    }
  } catch (error) {
    if (getFirebaseErrorCode(error)) {
      throw error;
    }

    // If the probe is blocked by the browser or network, let the SDK upload
    // attempt produce the final Firebase error instead of failing early.
  }
}

async function optimizeImageForUpload(file: File) {
  if (
    typeof window === "undefined" ||
    !file.type.startsWith("image/") ||
    file.type === "image/gif"
  ) {
    return { file, optimized: false };
  }

  try {
    const bitmap = await createImageBitmap(file);
    const longestSide = Math.max(bitmap.width, bitmap.height);
    const shouldOptimize = file.size > 1_250_000 || longestSide > 1800;

    if (!shouldOptimize) {
      bitmap.close();
      return { file, optimized: false };
    }

    const scale = Math.min(1, 1800 / longestSide);
    const width = Math.max(1, Math.round(bitmap.width * scale));
    const height = Math.max(1, Math.round(bitmap.height * scale));
    const canvas = document.createElement("canvas");
    canvas.width = width;
    canvas.height = height;
    const context = canvas.getContext("2d");

    if (!context) {
      bitmap.close();
      return { file, optimized: false };
    }

    context.drawImage(bitmap, 0, 0, width, height);
    bitmap.close();

    const blob = await new Promise<Blob | null>((resolve) => {
      canvas.toBlob(resolve, "image/jpeg", 0.84);
    });

    if (!blob || blob.size >= file.size) {
      return { file, optimized: false };
    }

    return {
      file: new File([blob], buildOptimizedImageFileName(file.name), {
        type: "image/jpeg",
        lastModified: file.lastModified,
      }),
      optimized: true,
    };
  } catch {
    return { file, optimized: false };
  }
}

function toDateValue(value: unknown) {
  if (!value) {
    return null;
  }

  if (typeof value === "string") {
    const parsed = new Date(value);
    return Number.isNaN(parsed.getTime()) ? null : parsed;
  }

  if (value instanceof Date) {
    return value;
  }

  if (
    typeof value === "object" &&
    "toDate" in (value as Record<string, unknown>)
  ) {
    const candidate = value as { toDate?: () => Date };
    if (typeof candidate.toDate === "function") {
      return candidate.toDate();
    }
  }

  return null;
}

function formatDateTime(value: Date | null) {
  if (!value) {
    return "Not yet available";
  }

  return new Intl.DateTimeFormat("en-IN", {
    dateStyle: "medium",
    timeStyle: "short",
  }).format(value);
}

function formatCurrency(amount: number, currency = "INR") {
  return new Intl.NumberFormat("en-IN", {
    style: "currency",
    currency,
    maximumFractionDigits: 0,
  }).format(amount || 0);
}

function getFirebaseErrorCode(error: unknown) {
  if (
    error &&
    typeof error === "object" &&
    "code" in error &&
    typeof (error as { code: string }).code === "string"
  ) {
    return (error as { code: string }).code;
  }

  return "";
}

function formatFirestoreError(error: unknown, fallback: string) {
  const code = getFirebaseErrorCode(error);
  const rawMessage =
    error &&
    typeof error === "object" &&
    "message" in error &&
    typeof (error as { message: string }).message === "string"
      ? (error as { message: string }).message
      : "";

  switch (code) {
    case "firebase/operation-timeout":
      return error instanceof Error ? error.message : fallback;
    case "storage/retry-limit-exceeded":
      return "Image upload timed out before Firebase Storage accepted it. Try one small JPG/PNG first. If this repeats, Firebase Storage is probably not fully enabled for this project yet.";
    case "storage/unauthorized":
      return "Firebase Storage rules blocked this image upload. Allow signed-in admins to write to the products folder in Storage rules.";
    case "storage/bucket-not-found":
      return "Firebase Storage is not enabled for this Firebase project yet. Open Firebase Console > Build > Storage, click Get started, create the default bucket, then refresh this admin panel.";
    case "storage/quota-exceeded":
      return "Firebase Storage quota is exceeded. Free storage space or upgrade the Firebase plan.";
    case "storage/canceled":
      return "Image upload was cancelled before it finished.";
    default:
      break;
  }

  if (
    rawMessage.includes("Cloud Firestore API has not been used") ||
    rawMessage.includes("firestore.googleapis.com") ||
    rawMessage.includes("Cloud Firestore API is disabled")
  ) {
    return "Cloud Firestore is not enabled for this Firebase project yet. Open Firebase Console > Build > Firestore Database, create the database, then refresh this admin panel and publish again.";
  }

  if (rawMessage) {
    return rawMessage;
  }

  return fallback;
}

function orderStatusTone(status: string) {
  const normalized = status.trim().toLowerCase();

  if (normalized === "delivered") {
    return "bg-emerald-50 text-emerald-700";
  }

  if (normalized === "cancelled") {
    return "bg-rose-50 text-rose-700";
  }

  if (normalized === "shipped") {
    return "bg-blue-50 text-blue-700";
  }

  return "bg-amber-50 text-amber-700";
}

function getFirebaseAuthCode(error: unknown) {
  return getFirebaseErrorCode(error);
}

function formatAdminAuthError(
  error: unknown,
  mode: "signin" | "signup" | "google",
) {
  const code = getFirebaseAuthCode(error);

  switch (code) {
    case "auth/email-already-in-use":
      return "This email already exists in Firebase. Switch to Sign in, use Google if that account was created with Google, or reset the password.";
    case "auth/invalid-credential":
    case "auth/invalid-login-credentials":
    case "auth/wrong-password":
      return "Wrong email or password. Try Sign in again, use Google for the same email, or reset the password.";
    case "auth/user-not-found":
      return "No email-password account exists for this email yet. Use Create admin or sign in with Google if that is how the account was created.";
    case "auth/weak-password":
      return "Use a stronger password with at least 6 characters.";
    case "auth/popup-closed-by-user":
      return "Google sign-in was closed before completion.";
    case "auth/popup-blocked":
      return "The browser blocked the Google sign-in popup. Allow popups for this site and try again.";
    default:
      return formatFirestoreError(
        error,
        mode === "signin"
          ? "Could not sign in."
          : mode === "signup"
            ? "Could not create the admin account."
            : "Google sign-in failed.",
      );
  }
}

function isAdminEmail(email: string | null | undefined) {
  return Boolean(
    email && configuredAdminEmails.includes(email.trim().toLowerCase()),
  );
}

function resolveAdminRole(
  existingRole: unknown,
  allowlisted: boolean,
): AdminRole {
  const currentRole = readString(existingRole, "customer") as AdminRole;

  if (!allowlisted) {
    return currentRole;
  }

  return currentRole === "super_admin" ? "super_admin" : "admin";
}

function parseProduct(
  snapshot: QueryDocumentSnapshot<DocumentData>,
): ProductRecord {
  const data = snapshot.data() as Record<string, unknown>;
  return parseProductRecord(snapshot.id, data);
}

function parseProductRecord(
  id: string,
  data: Record<string, unknown>,
): ProductRecord {
  const categoryIds = uniqueStrings([
    readString(data.categoryId),
    ...readStringArray(data.categoryIds),
    readString(data.category),
  ]);
  const categoryId = categoryIds[0] || productCategoryOptions[0].id;
  const basePrice = readNumber(
    data.basePrice,
    readNumber(data.mrp, readNumber(data.price)),
  );
  const salePrice = readNumber(
    data.salePrice,
    readNumber(data.price, basePrice),
  );
  const saleAlert = readString(data.saleAlert, readString(data.saleLabel));
  const variants = readProductVariants(data);
  const variantColorOptions = variants
    .map((variant) => parseProductColorToken(variant.colorName))
    .filter((option): option is ProductColorOption => option !== null);
  const colorOptions = uniqueColorOptions([
    ...readProductColorOptions(data),
    ...variantColorOptions,
  ]);
  const colors = colorOptions.map((option) => option.name);
  const colorHexes = colorOptions.map((option) => option.hex);

  return {
    id,
    name: readString(data.name, readString(data.title, "Untitled product")),
    slug: readString(data.slug, id),
    description: readString(data.description),
    categoryId,
    categoryLabel: readString(
      data.category,
      resolveProductCategoryLabel(categoryId),
    ),
    categoryIds,
    subCategory: readString(data.subCategory),
    brand: readString(data.brand),
    sku: readString(data.sku),
    tags: readStringArray(data.tags),
    basePrice,
    salePrice,
    discountPercent: readNumber(
      data.discountPercent,
      calculateDiscountPercent(basePrice, salePrice),
    ),
    currency: readString(data.currency, "INR"),
    imageUrls: uniqueStrings([
      ...readStringArray(data.imageUrls),
      ...readStringArray(data.images),
      readString(data.imageUrl),
    ]),
    colors,
    colorHexes,
    colorOptions,
    sizes: uniqueStrings([
      ...readStringArray(data.sizes),
      ...readStringArray(data.sizeOptions),
      ...variants.map((variant) => variant.size),
    ]),
    stockQuantity: readNumber(
      data.stockQuantity,
      variants.reduce((sum, variant) => sum + variant.stockQuantity, 0),
    ),
    variants,
    saleAlert,
    saleEndsAt: readString(data.saleEndsAt),
    variantSummary: readString(
      data.variantSummary,
      summarizeProductVariants(variants),
    ),
    ratingAverage: readNumber(data.ratingAverage),
    ratingCount: readNumber(data.ratingCount),
    isActive: readBoolean(data.isActive, true),
    isFeatured: readBoolean(data.isFeatured, false),
    createdAt: toDateValue(data.createdAt),
    updatedAt: toDateValue(data.updatedAt),
  };
}

function parseCustomerUser(
  snapshot: QueryDocumentSnapshot<DocumentData>,
): CustomerUserRecord {
  const data = snapshot.data() as Record<string, unknown>;
  const email = readString(data.email);
  const phone = readString(data.phone, readString(data.phoneNumber));
  const displayName =
    readString(data.name) ||
    readString(data.displayName) ||
    readString(data.fullName) ||
    email ||
    phone ||
    "Daily Shop user";

  return {
    uid: snapshot.id,
    name: displayName,
    email,
    phone,
    role: readString(data.role, "customer"),
    provider: readString(data.provider, readString(data.signInProvider)),
    photoUrl: readString(data.photoUrl, readString(data.photoURL)),
    createdAt: toDateValue(data.createdAt),
    lastLoginAt: toDateValue(data.lastLoginAt),
    updatedAt: toDateValue(data.updatedAt),
  };
}

function compareByFreshness(left: Date | null, right: Date | null) {
  const leftTime = left?.getTime() ?? 0;
  const rightTime = right?.getTime() ?? 0;
  return rightTime - leftTime;
}

function buildOrderItemSummary(value: unknown) {
  if (!Array.isArray(value)) {
    return { itemSummary: "Daily Shop order", itemCount: 0 };
  }

  const names: string[] = [];
  let itemCount = 0;

  for (const entry of value) {
    if (!entry || typeof entry !== "object") {
      continue;
    }

    const item = entry as Record<string, unknown>;
    const name =
      readString(item.productName) ||
      readString(item.name) ||
      readString(item.title);

    if (name) {
      names.push(name);
    }

    const quantity = readNumber(item.quantity, 0);
    itemCount += quantity > 0 ? quantity : 0;
  }

  const itemSummary =
    names.length === 0
      ? "Daily Shop order"
      : names.length === 1
        ? names[0]
        : names.length === 2
          ? `${names[0]}, ${names[1]}`
          : `${names[0]}, ${names[1]} +${names.length - 2} more`;

  return {
    itemSummary,
    itemCount: itemCount > 0 ? itemCount : names.length,
  };
}

function createEmptyOrderTracking(): OrderTrackingRecord {
  return {
    courierPartner: "",
    trackingNumber: "",
    trackingUrl: "",
    courierStatus: "Awaiting dispatch",
    statusNote: "Order received and waiting for courier assignment.",
    lastUpdatedAt: null,
  };
}

function parseOrderTracking(value: unknown): OrderTrackingRecord {
  if (!value || typeof value !== "object") {
    return createEmptyOrderTracking();
  }

  const data = value as Record<string, unknown>;
  const fallback = createEmptyOrderTracking();

  return {
    courierPartner: readString(data.courierPartner),
    trackingNumber: readString(data.trackingNumber),
    trackingUrl: readString(data.trackingUrl),
    courierStatus: readString(data.courierStatus, fallback.courierStatus),
    statusNote: readString(data.statusNote, fallback.statusNote),
    lastUpdatedAt: toDateValue(data.lastUpdatedAt),
  };
}

function createOrderTrackingDraft(
  tracking: OrderTrackingRecord,
): OrderTrackingDraft {
  return {
    courierPartner: tracking.courierPartner,
    trackingNumber: tracking.trackingNumber,
    trackingUrl: tracking.trackingUrl,
    courierStatus: tracking.courierStatus,
    statusNote: tracking.statusNote,
  };
}

function normalizeTrackingUrl(value: string) {
  const trimmed = value.trim();

  if (!trimmed) {
    return "";
  }

  if (/^https?:\/\//i.test(trimmed)) {
    return trimmed;
  }

  return `https://${trimmed}`;
}

function defaultCourierStatusForOrderStatus(status: string) {
  const normalized = status.trim().toLowerCase();

  if (normalized === "delivered") {
    return "Delivered";
  }

  if (normalized === "cancelled") {
    return "Cancelled";
  }

  if (normalized === "shipped") {
    return "In transit";
  }

  if (normalized === "packed") {
    return "Packed and ready";
  }

  if (normalized === "confirmed") {
    return "Order confirmed";
  }

  return "Awaiting dispatch";
}

function parseOrder(
  snapshot: QueryDocumentSnapshot<DocumentData>,
): OrderRecord {
  const data = snapshot.data() as Record<string, unknown>;
  const orderItems = buildOrderItemSummary(data.items);

  return {
    id: snapshot.id,
    userId: readString(data.userId),
    orderNumber: readString(data.orderNumber, snapshot.id),
    customerName: readString(data.customerName, "Daily Shop customer"),
    customerEmail: readString(data.customerEmail),
    customerPhone: readString(data.customerPhone),
    itemSummary: orderItems.itemSummary,
    itemCount: orderItems.itemCount,
    grandTotal: readNumber(data.grandTotal),
    paymentMethod: readString(data.paymentMethod, "COD"),
    paymentStatus: readString(data.paymentStatus, "Pending"),
    paymentRecord: readRecord(data.paymentRecord),
    orderStatus: readString(data.orderStatus, "Pending"),
    deliveryPincode: readString(data.deliveryPincode),
    tracking: parseOrderTracking(data.trackingDetails),
    createdAt: toDateValue(data.createdAt),
    updatedAt: toDateValue(data.updatedAt),
  };
}

function NoticeBanner({ notice }: { notice: Notice | null }) {
  if (!notice) {
    return null;
  }

  const tone =
    notice.type === "success"
      ? "border-emerald-200 bg-emerald-50 text-emerald-800"
      : "border-rose-200 bg-rose-50 text-rose-800";

  return (
    <div className={`rounded-2xl border px-4 py-3 text-sm ${tone}`}>
      {notice.message}
    </div>
  );
}

function MetricCard({
  label,
  value,
  detail,
  accent,
  icon: Icon,
}: {
  label: string;
  value: string;
  detail: string;
  accent: string;
  icon: typeof Box;
}) {
  return (
    <article
      className={`rounded-[28px] bg-gradient-to-br p-5 text-white shadow-[0_20px_50px_rgba(15,23,42,0.14)] ${accent}`}
    >
      <div className="flex items-center justify-between">
        <p className="text-sm font-semibold text-white/80">{label}</p>
        <div className="rounded-2xl bg-white/18 p-2">
          <Icon className="h-5 w-5" />
        </div>
      </div>
      <p className="mt-4 text-4xl font-black tracking-tight">{value}</p>
      <p className="mt-2 text-sm leading-6 text-white/80">{detail}</p>
    </article>
  );
}

function OrderTrackingEditor({
  order,
  busy,
  onSave,
}: {
  order: OrderRecord;
  busy: boolean;
  onSave: (order: OrderRecord, draft: OrderTrackingDraft) => Promise<void>;
}) {
  const [draft, setDraft] = useState<OrderTrackingDraft>(() =>
    createOrderTrackingDraft(order.tracking),
  );

  const normalizedDraft = {
    courierPartner: draft.courierPartner.trim(),
    trackingNumber: draft.trackingNumber.trim(),
    trackingUrl: draft.trackingUrl.trim(),
    courierStatus: draft.courierStatus.trim(),
    statusNote: draft.statusNote.trim(),
  };

  const normalizedCurrent = {
    courierPartner: order.tracking.courierPartner.trim(),
    trackingNumber: order.tracking.trackingNumber.trim(),
    trackingUrl: order.tracking.trackingUrl.trim(),
    courierStatus: order.tracking.courierStatus.trim(),
    statusNote: order.tracking.statusNote.trim(),
  };

  const isDirty =
    normalizedDraft.courierPartner !== normalizedCurrent.courierPartner ||
    normalizedDraft.trackingNumber !== normalizedCurrent.trackingNumber ||
    normalizedDraft.trackingUrl !== normalizedCurrent.trackingUrl ||
    normalizedDraft.courierStatus !== normalizedCurrent.courierStatus ||
    normalizedDraft.statusNote !== normalizedCurrent.statusNote;

  const trackingUrl = normalizeTrackingUrl(draft.trackingUrl);

  return (
    <div className="mt-4 rounded-[24px] border border-slate-200 bg-[#F8FAFD] p-4">
      <div className="flex flex-col gap-2 md:flex-row md:items-start md:justify-between">
        <div>
          <div className="flex items-center gap-2 text-sm font-bold text-slate-900">
            <Truck className="h-4 w-4 text-[#1660E7]" />
            Courier tracking
          </div>
          <p className="mt-1 text-xs leading-5 text-slate-500">
            Save courier partner, tracking ID, live status, and note for the
            customer app.
          </p>
        </div>
        <div className="rounded-2xl bg-white px-3 py-2 text-xs text-slate-500 shadow-sm">
          Last update: {formatDateTime(order.tracking.lastUpdatedAt)}
        </div>
      </div>

      <div className="mt-4 grid gap-3 md:grid-cols-2 xl:grid-cols-4">
        <label className="flex flex-col gap-2">
          <span className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
            Courier partner
          </span>
          <input
            className="rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
            placeholder="Shiprocket, Delhivery"
            value={draft.courierPartner}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                courierPartner: event.target.value,
              }))
            }
            disabled={busy}
          />
        </label>

        <label className="flex flex-col gap-2">
          <span className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
            Tracking ID
          </span>
          <input
            className="rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
            placeholder="AWB / shipment number"
            value={draft.trackingNumber}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                trackingNumber: event.target.value,
              }))
            }
            disabled={busy}
          />
        </label>

        <label className="flex flex-col gap-2">
          <span className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
            Courier status
          </span>
          <input
            className="rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
            placeholder="In transit, Out for delivery"
            value={draft.courierStatus}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                courierStatus: event.target.value,
              }))
            }
            disabled={busy}
          />
        </label>

        <label className="flex flex-col gap-2">
          <span className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
            Tracking link
          </span>
          <input
            className="rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
            placeholder="https://tracking.example.com/..."
            value={draft.trackingUrl}
            onChange={(event) =>
              setDraft((current) => ({
                ...current,
                trackingUrl: event.target.value,
              }))
            }
            disabled={busy}
          />
        </label>
      </div>

      <label className="mt-3 flex flex-col gap-2">
        <span className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
          Status note
        </span>
        <textarea
          className="min-h-[96px] rounded-[22px] border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
          placeholder="Shipment handed to courier and moving through the network."
          value={draft.statusNote}
          onChange={(event) =>
            setDraft((current) => ({
              ...current,
              statusNote: event.target.value,
            }))
          }
          disabled={busy}
        />
      </label>

      <div className="mt-4 flex flex-wrap items-center gap-3">
        <button
          type="button"
          className="inline-flex items-center gap-2 rounded-2xl bg-[#1660E7] px-4 py-3 text-sm font-semibold text-white shadow-[0_16px_30px_rgba(22,96,231,0.22)] transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
          onClick={() => void onSave(order, draft)}
          disabled={busy || !isDirty}
        >
          <Save className="h-4 w-4" />
          Save tracking
        </button>

        {trackingUrl ? (
          <a
            className="inline-flex items-center gap-2 rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm font-semibold text-slate-700 transition hover:border-[#1660E7] hover:text-[#1660E7]"
            href={trackingUrl}
            target="_blank"
            rel="noreferrer"
          >
            <ExternalLink className="h-4 w-4" />
            Open tracking link
          </a>
        ) : null}
      </div>
    </div>
  );
}

export function AdminConsole() {
  const [authReady, setAuthReady] = useState(false);
  const [adminSyncing, setAdminSyncing] = useState(false);
  const [currentUser, setCurrentUser] = useState<User | null>(null);
  const [profile, setProfile] = useState<AdminProfile | null>(null);
  const [authMode, setAuthMode] = useState<"signin" | "signup">("signin");
  const [email, setEmail] = useState(supportEmail);
  const [password, setPassword] = useState("");
  const [authBusy, setAuthBusy] = useState<
    "signin" | "signup" | "google" | "reset" | null
  >(null);
  const [authNotice, setAuthNotice] = useState<Notice | null>(null);
  const [pageNotice, setPageNotice] = useState<Notice | null>(null);
  const [users, setUsers] = useState<CustomerUserRecord[]>([]);
  const [usersLoading, setUsersLoading] = useState(false);
  const [products, setProducts] = useState<ProductRecord[]>([]);
  const [productsLoading, setProductsLoading] = useState(false);
  const [catalogRefreshKey, setCatalogRefreshKey] = useState(0);
  const [orders, setOrders] = useState<OrderRecord[]>([]);
  const [ordersLoading, setOrdersLoading] = useState(false);
  const [commerceSettings, setCommerceSettings] = useState<CommerceSettings>(
    defaultCommerceSettings,
  );
  const [commerceSettingsForm, setCommerceSettingsForm] =
    useState<CommerceSettingsFormState>(() => createCommerceSettingsForm());
  const [commerceSettingsLoading, setCommerceSettingsLoading] = useState(false);
  const [commerceSettingsBusy, setCommerceSettingsBusy] = useState(false);
  const [commerceSettingsNotice, setCommerceSettingsNotice] =
    useState<Notice | null>(null);
  const [catalogQuery, setCatalogQuery] = useState("");
  const [productForm, setProductForm] = useState<ProductFormState>(
    createEmptyProductForm(),
  );
  const [slugTouched, setSlugTouched] = useState(false);
  const [editingProductId, setEditingProductId] = useState<string | null>(null);
  const [productBusy, setProductBusy] = useState(false);
  const [imageUploadBusy, setImageUploadBusy] = useState(false);
  const [imageUploadProgress, setImageUploadProgress] = useState("");
  const [isImageDropActive, setIsImageDropActive] = useState(false);
  const [productNotice, setProductNotice] = useState<Notice | null>(null);
  const [orderBusyId, setOrderBusyId] = useState<string | null>(null);
  const [deletingOrderId, setDeletingOrderId] = useState<string | null>(null);
  const imageInputRef = useRef<HTMLInputElement | null>(null);

  const deferredCatalogQuery = useDeferredValue(
    catalogQuery.trim().toLowerCase(),
  );
  const hasAdminAccess =
    Boolean(currentUser && isAdminEmail(currentUser.email)) ||
    profile?.role === "admin" ||
    profile?.role === "super_admin";
  const productImageUrls = splitCsv(productForm.imageUrls);
  const productColorOptions = parseProductColorOptions(productForm.colors);

  useEffect(() => {
    if (!firebaseConfigReady || !auth || !db) {
      setAuthReady(true);
      return;
    }

    const firebaseAuth = auth;
    const firestore = db;
    let userDocUnsubscribe: (() => void) | undefined;

    const authUnsubscribe = onAuthStateChanged(
      firebaseAuth,
      async (nextUser) => {
        setAuthReady(true);
        setCurrentUser(nextUser);
        setProfile(null);
        setAuthNotice(null);
        setPageNotice(null);
        setUsers([]);
        setProducts([]);
        setOrders([]);
        setCommerceSettings(defaultCommerceSettings);
        setCommerceSettingsForm(createCommerceSettingsForm());
        setCommerceSettingsNotice(null);
        userDocUnsubscribe?.();
        userDocUnsubscribe = undefined;

        if (!nextUser) {
          setAdminSyncing(false);
          return;
        }

        const allowlisted = isAdminEmail(nextUser.email);

        if (allowlisted) {
          setAdminSyncing(true);

          try {
            const userRef = doc(firestore, "users", nextUser.uid);
            await withFirebaseTimeout(
              setDoc(
                userRef,
                {
                  name: nextUser.displayName || "Daily Shop Admin",
                  email: nextUser.email || "",
                  phone: nextUser.phoneNumber || "",
                  photoUrl: nextUser.photoURL || "",
                  role: "admin",
                  lastLoginAt: serverTimestamp(),
                },
                { merge: true },
              ),
              adminProfileSyncTimeoutMs,
              "Admin profile sync is taking longer than expected. You can still use the panel; product publishing will verify admin access again.",
            );
          } catch (error) {
            setAuthNotice({
              type: "error",
              message: formatFirestoreError(
                error,
                "Could not sync the admin profile.",
              ),
            });
          } finally {
            setAdminSyncing(false);
          }
        }

        userDocUnsubscribe = onSnapshot(
          doc(firestore, "users", nextUser.uid),
          (snapshot) => {
            const data = snapshot.exists()
              ? (snapshot.data() as Record<string, unknown>)
              : {};

            setProfile({
              uid: nextUser.uid,
              name:
                nextUser.displayName ||
                readString(data.name, "Daily Shop Admin"),
              email: nextUser.email || readString(data.email),
              phone: nextUser.phoneNumber || readString(data.phone),
              role: resolveAdminRole(data.role, allowlisted),
              photoUrl: nextUser.photoURL || readString(data.photoUrl),
              createdAt: toDateValue(data.createdAt),
              lastLoginAt: toDateValue(data.lastLoginAt),
            });
          },
          (error) => {
            setAuthNotice({
              type: "error",
              message: formatFirestoreError(
                error,
                "Could not load the admin profile.",
              ),
            });
          },
        );
      },
    );

    return () => {
      authUnsubscribe();
      userDocUnsubscribe?.();
    };
  }, []);

  useEffect(() => {
    if (!db || !hasAdminAccess) {
      setUsers([]);
      setUsersLoading(false);
      return;
    }

    const firestore = db;
    setUsersLoading(true);

    const usersUnsubscribe = onSnapshot(
      collection(firestore, "users"),
      (snapshot) => {
        const nextUsers = snapshot.docs
          .map(parseCustomerUser)
          .sort((left, right) =>
            compareByFreshness(
              left.lastLoginAt ?? left.updatedAt ?? left.createdAt,
              right.lastLoginAt ?? right.updatedAt ?? right.createdAt,
            ),
          );

        setUsers(nextUsers);
        setUsersLoading(false);
      },
      (error) => {
        setUsersLoading(false);
        setPageNotice({
          type: "error",
          message: formatFirestoreError(
            error,
            "Could not load customer users from Firestore.",
          ),
        });
      },
    );

    return () => {
      usersUnsubscribe();
    };
  }, [hasAdminAccess]);

  useEffect(() => {
    if (!currentUser || !hasAdminAccess) {
      setProducts([]);
      setProductsLoading(false);
      return;
    }

    const activeUser = currentUser;
    let cancelled = false;

    async function loadProducts() {
      setProductsLoading(true);

      try {
        const idToken = await activeUser.getIdToken();
        const response = await withFirebaseTimeout(
          fetch("/api/admin/products", {
            headers: {
              Authorization: `Bearer ${idToken}`,
            },
            cache: "no-store",
          }),
          productLoadTimeoutMs,
          "Product list is taking too long. Refresh the admin panel and try again.",
        );
        const result = (await response.json()) as ProductListApiResponse;

        if (!response.ok) {
          throw new Error(
            result.error || "Firebase rejected the product list request.",
          );
        }

        if (cancelled) {
          return;
        }

        const nextProducts = (result.products ?? [])
          .map((product) => parseProductRecord(product.id, product))
          .sort((left, right) =>
            compareByFreshness(
              left.updatedAt ?? left.createdAt,
              right.updatedAt ?? right.createdAt,
            ),
          );

        setProducts(nextProducts);
      } catch (error) {
        if (!cancelled) {
          setPageNotice({
            type: "error",
            message: formatFirestoreError(
              error,
              "Could not load products from Firestore.",
            ),
          });
        }
      } finally {
        if (!cancelled) {
          setProductsLoading(false);
        }
      }
    }

    void loadProducts();

    return () => {
      cancelled = true;
    };
  }, [currentUser, hasAdminAccess, catalogRefreshKey]);

  useEffect(() => {
    if (!db || !hasAdminAccess) {
      setOrders([]);
      setOrdersLoading(false);
      return;
    }

    const firestore = db;
    setOrdersLoading(true);

    const ordersUnsubscribe = onSnapshot(
      collection(firestore, "orders"),
      (snapshot) => {
        const nextOrders = snapshot.docs
          .map(parseOrder)
          .sort((left, right) =>
            compareByFreshness(
              left.createdAt ?? left.updatedAt,
              right.createdAt ?? right.updatedAt,
            ),
          );

        setOrders(nextOrders);
        setOrdersLoading(false);
      },
      (error) => {
        setOrdersLoading(false);
        setPageNotice({
          type: "error",
          message: formatFirestoreError(
            error,
            "Could not load customer orders from Firestore.",
          ),
        });
      },
    );

    return () => {
      ordersUnsubscribe();
    };
  }, [hasAdminAccess]);

  useEffect(() => {
    if (!db || !hasAdminAccess) {
      setCommerceSettings(defaultCommerceSettings);
      setCommerceSettingsForm(createCommerceSettingsForm());
      setCommerceSettingsLoading(false);
      return;
    }

    const firestore = db;
    setCommerceSettingsLoading(true);

    const settingsUnsubscribe = onSnapshot(
      doc(firestore, "settings", "commerce"),
      (snapshot) => {
        const nextSettings = snapshot.exists()
          ? parseCommerceSettings(snapshot.data() as Record<string, unknown>)
          : defaultCommerceSettings;

        setCommerceSettings(nextSettings);
        setCommerceSettingsForm(createCommerceSettingsForm(nextSettings));
        setCommerceSettingsLoading(false);
      },
      (error) => {
        setCommerceSettingsLoading(false);
        setCommerceSettingsNotice({
          type: "error",
          message: formatFirestoreError(
            error,
            "Could not load delivery charge settings from Firestore.",
          ),
        });
      },
    );

    return () => {
      settingsUnsubscribe();
    };
  }, [hasAdminAccess]);

  const filteredProducts = products.filter((product) => {
    if (!deferredCatalogQuery) {
      return true;
    }

    const haystack = [
      product.name,
      product.slug,
      product.brand,
      product.sku,
      product.categoryLabel,
      product.subCategory,
      product.categoryIds.join(" "),
      product.tags.join(" "),
      product.colors.join(" "),
      product.sizes.join(" "),
      product.saleAlert,
    ]
      .join(" ")
      .toLowerCase();

    return haystack.includes(deferredCatalogQuery);
  });

  const editingProduct =
    (editingProductId
      ? products.find((product) => product.id === editingProductId)
      : null) ?? null;

  const adminUsers = users.filter((user) => {
    const role = user.role.trim().toLowerCase();
    return role === "admin" || role === "super_admin";
  }).length;
  const customerUsers = Math.max(0, users.length - adminUsers);
  const usersWithPhone = users.filter((user) => user.phone.trim()).length;
  const activeProducts = products.filter((product) => product.isActive).length;
  const draftProducts = products.length - activeProducts;
  const pendingOrders = orders.filter((order) => {
    const status = order.orderStatus.trim().toLowerCase();
    return status !== "delivered" && status !== "cancelled";
  }).length;
  const totalRevenue = orders.reduce((sum, order) => sum + order.grandTotal, 0);

  function resetProductEditorState(clearNotice: boolean) {
    startTransition(() => {
      setEditingProductId(null);
      setProductForm(createEmptyProductForm());
      setSlugTouched(false);
      if (clearNotice) {
        setProductNotice(null);
      }
    });
  }

  function resetProductEditor() {
    resetProductEditorState(true);
  }

  function resetProductEditorAfterSave() {
    resetProductEditorState(false);
  }

  function updateCommerceSettingsField(
    field: keyof CommerceSettingsFormState,
    value: string,
  ) {
    setCommerceSettingsNotice(null);
    setCommerceSettingsForm((current) => ({ ...current, [field]: value }));
  }

  async function handleCommerceSettingsSubmit(
    event: FormEvent<HTMLFormElement>,
  ) {
    event.preventDefault();

    if (!db || !currentUser || !hasAdminAccess) {
      setCommerceSettingsNotice({
        type: "error",
        message: "Sign in as an admin before editing delivery charges.",
      });
      return;
    }

    setCommerceSettingsBusy(true);
    setCommerceSettingsNotice(null);

    try {
      const shippingCharge = readCurrencyInput(
        commerceSettingsForm.shippingCharge,
        "Shipping charge",
      );
      const freeShippingMinimum = readCurrencyInput(
        commerceSettingsForm.freeShippingMinimum,
        "Free shipping minimum",
      );
      const codFee = readCurrencyInput(
        commerceSettingsForm.codFee,
        "Pay-on-delivery fee",
      );
      const paymentServerUrl = readUrlInput(
        commerceSettingsForm.paymentServerUrl,
        "Payment server URL",
      );

      await withFirebaseTimeout(
        setDoc(
          doc(db, "settings", "commerce"),
          {
            shippingCharge,
            freeShippingMinimum,
            codFee,
            paymentServerUrl,
            currency: "INR",
            updatedAt: serverTimestamp(),
            updatedBy: currentUser.email ?? "",
            updatedByUid: currentUser.uid,
          },
          { merge: true },
        ),
        commerceSettingsSaveTimeoutMs,
        "Delivery settings save is taking too long. Check Firebase connection and try again.",
      );

      setCommerceSettingsNotice({
        type: "success",
        message:
          "Delivery charges saved. The customer app reads this setting live from Firestore.",
      });
    } catch (error) {
      setCommerceSettingsNotice({
        type: "error",
        message: formatFirestoreError(
          error,
          "Could not save delivery charge settings.",
        ),
      });
    } finally {
      setCommerceSettingsBusy(false);
    }
  }

  function beginEditProduct(product: ProductRecord) {
    startTransition(() => {
      setEditingProductId(product.id);
      setSlugTouched(true);
      setProductNotice(null);
      setProductForm({
        name: product.name,
        slug: product.slug,
        description: product.description,
        categoryId: product.categoryId,
        categoryIds: product.categoryIds
          .filter((categoryId) => categoryId !== product.categoryId)
          .join(", "),
        subCategory: product.subCategory,
        brand: product.brand,
        sku: product.sku,
        tags: product.tags.join(", "),
        basePrice: String(product.basePrice || ""),
        salePrice: String(product.salePrice || ""),
        colors:
          product.colorOptions.length > 0
            ? product.colorOptions.map(formatProductColorOption).join(", ")
            : product.colors.join(", "),
        sizes: product.sizes.join(", "),
        stockQuantity: product.stockQuantity
          ? String(product.stockQuantity)
          : "",
        saleAlert: product.saleAlert,
        saleEndsAt: product.saleEndsAt,
        currency: product.currency || "INR",
        imageUrls: product.imageUrls.join(", "),
        variantRows: formatProductVariantRows(product.variants),
        variantSummary: product.variantSummary,
        isActive: product.isActive,
        isFeatured: product.isFeatured,
      });
    });
  }

  function updateProductField<K extends keyof ProductFormState>(
    key: K,
    value: ProductFormState[K],
  ) {
    setProductNotice(null);

    setProductForm((current) => {
      const next = { ...current, [key]: value };

      if (key === "name" && !slugTouched) {
        next.slug = slugify(String(value));
      }

      return next;
    });
  }

  function removeProductImage(index: number) {
    setProductNotice(null);
    setProductForm((current) => {
      const nextUrls = splitCsv(current.imageUrls);
      nextUrls.splice(index, 1);
      return { ...current, imageUrls: nextUrls.join(", ") };
    });
  }

  function openProductImagePicker() {
    if (!imageUploadBusy) {
      setIsImageDropActive(false);
      imageInputRef.current?.click();
    }
  }

  function handleImageZoneKeyDown(event: KeyboardEvent<HTMLDivElement>) {
    if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();
      openProductImagePicker();
    }
  }

  function handleImageDragEnter(event: DragEvent<HTMLDivElement>) {
    event.preventDefault();
    event.stopPropagation();

    if (!imageUploadBusy) {
      setIsImageDropActive(true);
    }
  }

  function handleImageDragOver(event: DragEvent<HTMLDivElement>) {
    event.preventDefault();
    event.stopPropagation();
    event.dataTransfer.dropEffect = "copy";

    if (!imageUploadBusy) {
      setIsImageDropActive(true);
    }
  }

  function handleImageDragLeave(event: DragEvent<HTMLDivElement>) {
    event.preventDefault();
    event.stopPropagation();
    setIsImageDropActive(false);
  }

  async function uploadImageFile(
    fileRef: StorageReference,
    file: File,
    metadata: UploadMetadata,
    onProgress: (progress: number) => void,
  ) {
    await new Promise<void>((resolve, reject) => {
      const uploadTask = uploadBytesResumable(fileRef, file, metadata);

      uploadTask.on(
        "state_changed",
        (snapshot) => {
          if (snapshot.totalBytes > 0) {
            onProgress(
              Math.round(
                (snapshot.bytesTransferred / snapshot.totalBytes) * 100,
              ),
            );
          }
        },
        reject,
        resolve,
      );
    });
  }

  async function uploadProductImages(files: File[]) {
    if (!files.length || !storage) {
      return;
    }

    if (!hasAdminAccess) {
      setProductNotice({
        type: "error",
        message: "You need admin access before uploading images.",
      });
      return;
    }

    setImageUploadBusy(true);
    setImageUploadProgress("Preparing images...");
    setProductNotice(null);

    try {
      const slugBase = sanitizeStorageSegment(
        productForm.slug || productForm.name || "product",
      );
      const uploadedUrls: string[] = [];
      let optimizedCount = 0;
      const imageFiles = files.filter((file) => file.type.startsWith("image/"));

      if (!imageFiles.length) {
        setProductNotice({
          type: "error",
          message:
            "No image files were uploaded. Please choose a valid PNG, JPG, or WebP image.",
        });
        return;
      }

      setImageUploadProgress("Checking Firebase Storage...");
      await assertFirebaseStorageBucketReady();

      for (const [index, file] of imageFiles.entries()) {
        const prepared = await optimizeImageForUpload(file);
        const uploadFile = prepared.file;

        if (prepared.optimized) {
          optimizedCount += 1;
        }

        if (uploadFile.size > 8_000_000) {
          throw new Error(
            `${file.name} is too large after optimization. Use an image below 8 MB.`,
          );
        }

        const path = `products/${slugBase}/${buildStorageFileName(uploadFile.name)}`;
        const fileRef = storageRef(storage, path);
        setImageUploadProgress(
          `Uploading ${index + 1}/${imageFiles.length}: ${uploadFile.name}`,
        );
        await uploadImageFile(
          fileRef,
          uploadFile,
          {
            contentType: uploadFile.type || "image/jpeg",
            cacheControl: "public,max-age=31536000",
            customMetadata: {
              originalName: file.name,
              optimized: String(prepared.optimized),
            },
          },
          (progress) => {
            setImageUploadProgress(
              `Uploading ${index + 1}/${imageFiles.length}: ${progress}%`,
            );
          },
        );
        uploadedUrls.push(await getDownloadURL(fileRef));
      }

      if (!uploadedUrls.length) {
        setProductNotice({
          type: "error",
          message:
            "No image files were uploaded. Please choose a valid image file.",
        });
        return;
      }

      const nextImageUrls = uniqueStrings([
        ...splitCsv(productForm.imageUrls),
        ...uploadedUrls,
      ]);

      setProductForm((current) => ({
        ...current,
        imageUrls: uniqueStrings([
          ...splitCsv(current.imageUrls),
          ...uploadedUrls,
        ]).join(", "),
      }));

      if (editingProductId && db) {
        await updateDoc(doc(db, "products", editingProductId), {
          ...buildProductImageFields(nextImageUrls),
          ...buildProductVisibilityFields(productForm.isActive),
          updatedAt: serverTimestamp(),
        });
      }

      setProductNotice({
        type: "success",
        message: editingProductId
          ? `Uploaded ${uploadedUrls.length} image${uploadedUrls.length === 1 ? "" : "s"} and saved it to this ${productForm.isActive ? "live" : "draft"} product.${optimizedCount ? ` Optimized ${optimizedCount} large photo${optimizedCount === 1 ? "" : "s"} before upload.` : ""}`
          : `Uploaded ${uploadedUrls.length} image${uploadedUrls.length === 1 ? "" : "s"} into the form. Fill the required product details, keep Product visibility on, then click Publish product to show it in the customer app.${optimizedCount ? ` Optimized ${optimizedCount} large photo${optimizedCount === 1 ? "" : "s"} before upload.` : ""}`,
      });
    } catch (error) {
      setProductNotice({
        type: "error",
        message: formatFirestoreError(
          error,
          "Could not upload the selected images.",
        ),
      });
    } finally {
      setImageUploadBusy(false);
      setImageUploadProgress("");
    }
  }

  async function handleProductImageUpload(
    event: ChangeEvent<HTMLInputElement>,
  ) {
    const files = Array.from(event.target.files ?? []);
    event.target.value = "";
    await uploadProductImages(files);
  }

  async function handleImageDrop(event: DragEvent<HTMLDivElement>) {
    event.preventDefault();
    event.stopPropagation();
    setIsImageDropActive(false);

    if (imageUploadBusy) {
      return;
    }

    await uploadProductImages(Array.from(event.dataTransfer.files ?? []));
  }

  async function handleEmailAuth(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();

    if (!auth) {
      return;
    }

    const firebaseAuth = auth;
    const normalizedEmail = email.trim().toLowerCase();

    if (!normalizedEmail || !password.trim()) {
      setAuthNotice({
        type: "error",
        message: "Enter the admin email and password first.",
      });
      return;
    }

    if (authMode === "signup" && !isAdminEmail(normalizedEmail)) {
      setAuthNotice({
        type: "error",
        message:
          "This email is not in the admin allowlist. Update NEXT_PUBLIC_ADMIN_EMAILS first if needed.",
      });
      return;
    }

    setAuthBusy(authMode);
    setAuthNotice(null);

    try {
      if (authMode === "signin") {
        await signInWithEmailAndPassword(
          firebaseAuth,
          normalizedEmail,
          password,
        );
      } else {
        await createUserWithEmailAndPassword(
          firebaseAuth,
          normalizedEmail,
          password,
        );
      }
    } catch (error) {
      if (
        authMode === "signup" &&
        getFirebaseAuthCode(error) === "auth/email-already-in-use"
      ) {
        setAuthMode("signin");
      }

      setAuthNotice({
        type: "error",
        message: formatAdminAuthError(error, authMode),
      });
    } finally {
      setAuthBusy(null);
    }
  }

  async function handleGoogleLogin() {
    if (!auth || !googleProvider) {
      return;
    }

    const firebaseAuth = auth;
    const provider = googleProvider;
    setAuthBusy("google");
    setAuthNotice(null);

    try {
      await signInWithPopup(firebaseAuth, provider);
    } catch (error) {
      setAuthNotice({
        type: "error",
        message: formatAdminAuthError(error, "google"),
      });
    } finally {
      setAuthBusy(null);
    }
  }

  async function handlePasswordReset() {
    if (!auth) {
      return;
    }

    const firebaseAuth = auth;
    const normalizedEmail = email.trim().toLowerCase();

    if (!normalizedEmail) {
      setAuthNotice({
        type: "error",
        message: "Enter the admin email first, then use password reset.",
      });
      return;
    }

    setAuthBusy("reset");
    setAuthNotice(null);

    try {
      await sendPasswordResetEmail(firebaseAuth, normalizedEmail);
      setAuthMode("signin");
      setAuthNotice({
        type: "success",
        message: `Password reset email sent to ${normalizedEmail}. Open that mailbox, set a new password, then sign in.`,
      });
    } catch (error) {
      setAuthNotice({
        type: "error",
        message: formatAdminAuthError(error, "signin"),
      });
    } finally {
      setAuthBusy(null);
    }
  }

  async function handleSignOut() {
    if (!auth) {
      return;
    }

    const firebaseAuth = auth;

    await signOut(firebaseAuth);
    setPassword("");
    resetProductEditor();
  }

  async function handleProductSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();

    if (!db || !hasAdminAccess) {
      return;
    }

    const trimmedName = productForm.name.trim();
    const finalSlug = (productForm.slug.trim() || slugify(trimmedName)).trim();
    const basePrice = parseMoney(productForm.basePrice);
    const rawSalePrice = productForm.salePrice.trim()
      ? parseMoney(productForm.salePrice)
      : basePrice;
    const stockQuantity = parseOptionalInteger(productForm.stockQuantity);
    const categoryIds = uniqueStrings([
      productForm.categoryId,
      ...splitCsv(productForm.categoryIds),
    ]);
    const categoryId = categoryIds[0] || productCategoryOptions[0].id;
    const categoryLabel = resolveProductCategoryLabel(categoryId);
    const tags = splitCsv(productForm.tags);
    const parsedColorOptions = parseProductColorOptions(productForm.colors);
    const variantRowCount = productForm.variantRows
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter(Boolean).length;
    const variants = parseProductVariantRows(productForm.variantRows, basePrice);
    const variantColorOptions = variants
      .map((variant) => parseProductColorToken(variant.colorName))
      .filter((option): option is ProductColorOption => option !== null);
    const colorOptions = uniqueColorOptions([
      ...parsedColorOptions,
      ...variantColorOptions,
    ]);
    const colors = colorOptions.map((option) => option.name);
    const colorHexes = colorOptions.map((option) => option.hex);
    const sizes = uniqueStrings([
      ...splitCsv(productForm.sizes),
      ...variants.map((variant) => variant.size),
    ]);
    const imageUrls = splitCsv(productForm.imageUrls);
    const saleAlert = productForm.saleAlert.trim();
    const discountPercent = calculateDiscountPercent(basePrice, rawSalePrice);
    const effectiveStockQuantity =
      variants.length > 0
        ? variants.reduce((sum, variant) => sum + variant.stockQuantity, 0)
        : stockQuantity;
    const variantSummary =
      productForm.variantSummary.trim() || summarizeProductVariants(variants);

    if (!trimmedName) {
      setProductNotice({ type: "error", message: "Product name is required." });
      return;
    }

    if (!finalSlug) {
      setProductNotice({ type: "error", message: "Product slug is required." });
      return;
    }

    if (!Number.isFinite(basePrice) || basePrice <= 0) {
      setProductNotice({
        type: "error",
        message: "Base price must be a valid amount greater than zero.",
      });
      return;
    }

    if (!Number.isFinite(rawSalePrice) || rawSalePrice <= 0) {
      setProductNotice({
        type: "error",
        message: "Sale price must be a valid amount greater than zero.",
      });
      return;
    }

    if (rawSalePrice > basePrice) {
      setProductNotice({
        type: "error",
        message: "Sale price should not be higher than the base price.",
      });
      return;
    }

    if (categoryIds.length === 0) {
      setProductNotice({
        type: "error",
        message: "Select at least one product category.",
      });
      return;
    }

    if (!Number.isFinite(stockQuantity) || stockQuantity < 0) {
      setProductNotice({
        type: "error",
        message: "Stock quantity must be blank, zero, or a valid whole number.",
      });
      return;
    }

    if (variantRowCount > 0 && variants.length !== variantRowCount) {
      setProductNotice({
        type: "error",
        message:
          "Variant rows must use: Option | optional color | sale price | MRP | stock. Example: 250g | 149 | 199 | 20.",
      });
      return;
    }

    setProductBusy(true);
    setProductNotice(null);

    const payload = {
      name: trimmedName,
      title: trimmedName,
      slug: finalSlug,
      description: productForm.description.trim(),
      categoryId,
      category: categoryLabel,
      categoryIds,
      subCategory: productForm.subCategory.trim(),
      brand: productForm.brand.trim(),
      sku: productForm.sku.trim(),
      tags,
      basePrice,
      salePrice: rawSalePrice,
      price: rawSalePrice,
      mrp: basePrice,
      discountPercent,
      currency: (productForm.currency.trim() || "INR").toUpperCase(),
      ...buildProductImageFields(imageUrls),
      colors,
      colorNames: colors,
      colorHexes,
      colorOptions,
      sizes,
      sizeOptions: sizes,
      stockQuantity: effectiveStockQuantity,
      variants,
      saleAlert,
      saleLabel: saleAlert,
      saleEndsAt: productForm.saleEndsAt.trim(),
      variantSummary,
      ratingAverage: editingProduct?.ratingAverage ?? 0,
      ratingCount: editingProduct?.ratingCount ?? 0,
      ...buildProductVisibilityFields(productForm.isActive),
      isFeatured: productForm.isFeatured,
      searchKeywords: buildProductSearchKeywords([
        trimmedName,
        finalSlug,
        categoryLabel,
        productForm.subCategory,
        productForm.brand,
        productForm.sku,
        saleAlert,
        variantSummary,
        productForm.description,
        ...tags,
        ...colors,
        ...sizes,
        ...variants.flatMap((variant) => [
          variant.size,
          variant.colorName,
          String(variant.price),
        ]),
      ]),
      updatedAt: serverTimestamp(),
    };

    try {
      if (!currentUser) {
        throw new Error(
          "Admin session expired. Sign in again and retry publishing.",
        );
      }

      const idToken = await currentUser.getIdToken();
      const response = await withFirebaseTimeout(
        fetch("/api/admin/products", {
          method: editingProductId ? "PATCH" : "POST",
          headers: {
            Authorization: `Bearer ${idToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            productId: editingProductId,
            product: payload,
          }),
        }),
        productSaveTimeoutMs,
        "Product save is taking too long. Check your internet/Firebase connection, refresh the admin panel, and try again.",
      );
      const result = (await response.json()) as ProductSaveApiResponse;

      if (!response.ok) {
        throw new Error(
          result.error ||
            "Firebase rejected the product save. Check Firestore rules and admin access.",
        );
      }

      setCatalogRefreshKey((value) => value + 1);

      if (editingProductId) {
        setProductNotice({ type: "success", message: "Product updated." });
      } else {
        resetProductEditorAfterSave();
        setProductNotice({
          type: "success",
          message:
            "Live product added to Firestore. It will appear in the customer app automatically.",
        });
      }
    } catch (error) {
      setProductNotice({
        type: "error",
        message: formatFirestoreError(error, "Could not save the product."),
      });
    } finally {
      setProductBusy(false);
    }
  }

  async function sendOrderNotification(
    order: OrderRecord,
    payload: OrderNotificationPayload,
  ): Promise<OrderNotificationResult> {
    if (!currentUser) {
      return {
        sent: false,
        error: "admin session was not ready",
      };
    }

    if (!order.userId) {
      return {
        sent: false,
        message: "this older order does not have a customer user id yet",
      };
    }

    try {
      const idToken = await currentUser.getIdToken();
      const response = await fetch("/api/notifications/order-update", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${idToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          userId: order.userId,
          orderId: order.id,
          orderNumber: order.orderNumber,
          ...payload,
        }),
      });
      const result = (await response
        .json()
        .catch(() => ({}))) as OrderNotificationApiResponse;

      if (!response.ok) {
        return {
          sent: false,
          error: result.error ?? "push notification request failed",
        };
      }

      return {
        sent: Boolean(result.sent),
        message: result.message,
        successCount: result.successCount,
      };
    } catch (error) {
      return {
        sent: false,
        error:
          error instanceof Error
            ? error.message
            : "push notification request failed",
      };
    }
  }

  async function handleOrderStatusChange(
    order: OrderRecord,
    nextStatus: string,
  ) {
    if (!db || !hasAdminAccess) {
      return;
    }

    const firestore = db;
    const existingTracking = order.tracking;
    const currentDefaultStatus = defaultCourierStatusForOrderStatus(
      order.orderStatus,
    ).toLowerCase();
    const existingCourierStatus = existingTracking.courierStatus.trim();
    const nextCourierStatus =
      !existingCourierStatus ||
      existingCourierStatus.toLowerCase() === currentDefaultStatus ||
      existingCourierStatus.toLowerCase() === "awaiting dispatch"
        ? defaultCourierStatusForOrderStatus(nextStatus)
        : existingCourierStatus;

    setOrderBusyId(order.id);
    setPageNotice(null);

    try {
      await updateDoc(doc(firestore, "orders", order.id), {
        orderStatus: nextStatus,
        trackingDetails: {
          courierPartner: existingTracking.courierPartner.trim(),
          trackingNumber: existingTracking.trackingNumber.trim(),
          trackingUrl: normalizeTrackingUrl(existingTracking.trackingUrl),
          courierStatus: nextCourierStatus,
          statusNote: existingTracking.statusNote.trim(),
          lastUpdatedAt: serverTimestamp(),
        },
        updatedAt: serverTimestamp(),
      });

      const notification = await sendOrderNotification(order, {
        title: `Daily Shop order ${nextStatus}`,
        body: `${order.orderNumber} is now ${nextStatus}.`,
        data: {
          type: "order_status",
          orderStatus: nextStatus,
          courierStatus: nextCourierStatus,
        },
      });

      if (notification.sent) {
        setPageNotice({
          type: "success",
          message: `Order status updated to ${nextStatus} and customer notified.`,
        });
      } else if (notification.error) {
        setPageNotice({
          type: "error",
          message: `Order status updated to ${nextStatus}, but push notification failed: ${notification.error}.`,
        });
      } else {
        setPageNotice({
          type: "success",
          message: `Order status updated to ${nextStatus}. ${notification.message ?? "No customer device token found yet."}`,
        });
      }
    } catch (error) {
      setPageNotice({
        type: "error",
        message: formatFirestoreError(
          error,
          "Could not update the order status.",
        ),
      });
    } finally {
      setOrderBusyId(null);
    }
  }

  async function handleTrackingSave(
    order: OrderRecord,
    draft: OrderTrackingDraft,
  ) {
    if (!db || !hasAdminAccess) {
      return;
    }

    const firestore = db;
    setOrderBusyId(order.id);
    setPageNotice(null);

    try {
      const courierPartner = draft.courierPartner.trim();
      const trackingNumber = draft.trackingNumber.trim();
      const trackingUrl = normalizeTrackingUrl(draft.trackingUrl);
      const courierStatus =
        draft.courierStatus.trim() ||
        defaultCourierStatusForOrderStatus(order.orderStatus);
      const statusNote = draft.statusNote.trim();

      await updateDoc(doc(firestore, "orders", order.id), {
        trackingDetails: {
          courierPartner,
          trackingNumber,
          trackingUrl,
          courierStatus,
          statusNote,
          lastUpdatedAt: serverTimestamp(),
        },
        updatedAt: serverTimestamp(),
      });

      const notification = await sendOrderNotification(order, {
        title: `Tracking updated for ${order.orderNumber}`,
        body: trackingNumber
          ? `${courierPartner || "Courier"}: ${courierStatus}. Tracking ID ${trackingNumber}.`
          : `${courierPartner || "Courier"}: ${courierStatus}.`,
        data: {
          type: "order_tracking",
          courierPartner,
          trackingNumber,
          trackingUrl,
          courierStatus,
        },
      });

      if (notification.sent) {
        setPageNotice({
          type: "success",
          message: `Tracking details saved for ${order.orderNumber} and customer notified.`,
        });
      } else if (notification.error) {
        setPageNotice({
          type: "error",
          message: `Tracking saved for ${order.orderNumber}, but push notification failed: ${notification.error}.`,
        });
      } else {
        setPageNotice({
          type: "success",
          message: `Tracking details saved for ${order.orderNumber}. ${notification.message ?? "No customer device token found yet."}`,
        });
      }
    } catch (error) {
      setPageNotice({
        type: "error",
        message: formatFirestoreError(
          error,
          "Could not save tracking details.",
        ),
      });
    } finally {
      setOrderBusyId(null);
    }
  }

  async function handleOrderDelete(order: OrderRecord) {
    if (!db || !hasAdminAccess) {
      return;
    }

    const confirmed = window.confirm(
      `Delete ${order.orderNumber} permanently?\n\nThis removes it from the admin panel and the customer's order history. Use this only for unwanted or test orders.`,
    );

    if (!confirmed) {
      return;
    }

    const firestore = db;
    setDeletingOrderId(order.id);
    setPageNotice(null);

    try {
      await deleteDoc(doc(firestore, "orders", order.id));
      setPageNotice({
        type: "success",
        message: `${order.orderNumber} deleted successfully.`,
      });
    } catch (error) {
      setPageNotice({
        type: "error",
        message: formatFirestoreError(error, "Could not delete the order."),
      });
    } finally {
      setDeletingOrderId(null);
    }
  }

  if (!firebaseConfigReady) {
    return (
      <main className="min-h-screen bg-[radial-gradient(circle_at_top_left,_rgba(22,96,231,0.10),_transparent_30%),radial-gradient(circle_at_bottom_right,_rgba(245,124,0,0.10),_transparent_28%),#f4f7fb] px-4 py-8">
        <div className="mx-auto max-w-3xl rounded-[32px] border border-white/80 bg-white/90 p-6 shadow-[0_24px_60px_rgba(15,23,42,0.12)]">
          <div className="flex items-center gap-3">
            <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-[#101a2d] text-white">
              <AlertCircle className="h-6 w-6" />
            </div>
            <div>
              <p className="text-2xl font-black tracking-tight text-[#101a2d]">
                Firebase admin setup is incomplete
              </p>
              <p className="mt-1 text-sm text-slate-600">
                Add the missing public env keys to <code>.env.local</code>{" "}
                before using the admin panel.
              </p>
            </div>
          </div>

          <div className="mt-6 rounded-[24px] border border-slate-200 bg-slate-50 p-5">
            <p className="text-sm font-semibold text-slate-900">Missing keys</p>
            <ul className="mt-3 list-disc space-y-2 pl-5 text-sm text-slate-600">
              {missingFirebaseEnvKeys.map((key) => (
                <li key={key}>{key}</li>
              ))}
            </ul>
          </div>
        </div>
      </main>
    );
  }

  if (!authReady || adminSyncing) {
    return (
      <main className="flex min-h-screen items-center justify-center bg-[radial-gradient(circle_at_top_left,_rgba(22,96,231,0.10),_transparent_30%),radial-gradient(circle_at_bottom_right,_rgba(245,124,0,0.10),_transparent_28%),#f4f7fb] px-4">
        <div className="rounded-[28px] border border-white/80 bg-white/90 px-6 py-5 text-center shadow-[0_24px_60px_rgba(15,23,42,0.12)]">
          <LoaderCircle className="mx-auto h-8 w-8 animate-spin text-[#1660E7]" />
          <p className="mt-4 text-lg font-bold text-[#101a2d]">
            {adminSyncing ? "Syncing admin access" : "Loading Daily Shop admin"}
          </p>
          <p className="mt-2 text-sm text-slate-600">
            Firebase auth and Firestore access are being prepared.
          </p>
        </div>
      </main>
    );
  }

  if (!currentUser) {
    return (
      <main className="min-h-screen bg-[radial-gradient(circle_at_top_left,_rgba(22,96,231,0.10),_transparent_30%),radial-gradient(circle_at_bottom_right,_rgba(245,124,0,0.10),_transparent_28%),#f4f7fb] px-4 py-8">
        <div className="mx-auto grid max-w-6xl gap-6 lg:grid-cols-[minmax(0,1.1fr)_440px]">
          <section className="rounded-[34px] bg-[#101a2d] p-6 text-white shadow-[0_24px_70px_rgba(16,26,45,0.28)]">
            <div className="inline-flex items-center rounded-full bg-white/10 px-3 py-1 text-xs font-bold uppercase tracking-[0.22em] text-blue-100">
              Daily Shop Admin
            </div>
            <h1 className="mt-5 max-w-xl text-4xl font-black tracking-tight">
              Manage products, stock, and pricing from one Firebase-backed
              dashboard.
            </h1>
            <p className="mt-4 max-w-2xl text-sm leading-7 text-slate-300">
              This panel is connected for real admin work: Firebase login, live
              Firestore products, pricing control, and direct product create or
              edit flows.
            </p>

            <div className="mt-8 grid gap-4 sm:grid-cols-3">
              <div className="rounded-[24px] border border-white/10 bg-white/6 p-4">
                <PackagePlus className="h-5 w-5 text-[#ffb25a]" />
                <p className="mt-4 text-lg font-black">Catalog</p>
                <p className="mt-2 text-sm text-slate-300">
                  Add and edit real Firestore products.
                </p>
              </div>
              <div className="rounded-[24px] border border-white/10 bg-white/6 p-4">
                <PencilLine className="h-5 w-5 text-[#75a6ff]" />
                <p className="mt-4 text-lg font-black">Pricing</p>
                <p className="mt-2 text-sm text-slate-300">
                  Update prices, tags, and live catalog state fast.
                </p>
              </div>
              <div className="rounded-[24px] border border-white/10 bg-white/6 p-4">
                <ShieldCheck className="h-5 w-5 text-[#75d17d]" />
                <p className="mt-4 text-lg font-black">Admin access</p>
                <p className="mt-2 text-sm text-slate-300">
                  Allowlisted emails bootstrap as admins.
                </p>
              </div>
            </div>
          </section>

          <section className="rounded-[34px] border border-white/80 bg-white/92 p-6 shadow-[0_24px_60px_rgba(15,23,42,0.12)]">
            <div className="flex items-center justify-between gap-3">
              <div>
                <p className="text-3xl font-black tracking-tight text-[#101a2d]">
                  Admin login
                </p>
                <p className="mt-2 text-sm text-slate-600">
                  Use the allowlisted admin email or Google account.
                </p>
              </div>
              <div className="rounded-2xl bg-[#eef2ff] px-3 py-2 text-xs font-bold uppercase tracking-[0.18em] text-[#1552CE]">
                Firebase
              </div>
            </div>

            <div className="mt-5 flex gap-2 rounded-2xl bg-slate-100 p-1">
              <button
                type="button"
                className={`flex-1 rounded-2xl px-4 py-2 text-sm font-semibold transition ${
                  authMode === "signin"
                    ? "bg-white text-[#101a2d] shadow-sm"
                    : "text-slate-500"
                }`}
                onClick={() => setAuthMode("signin")}
              >
                Sign in
              </button>
              <button
                type="button"
                className={`flex-1 rounded-2xl px-4 py-2 text-sm font-semibold transition ${
                  authMode === "signup"
                    ? "bg-white text-[#101a2d] shadow-sm"
                    : "text-slate-500"
                }`}
                onClick={() => setAuthMode("signup")}
              >
                Create admin
              </button>
            </div>

            <form className="mt-5 space-y-4" onSubmit={handleEmailAuth}>
              <label className="block">
                <span className="text-sm font-semibold text-slate-700">
                  Admin email
                </span>
                <input
                  className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                  type="email"
                  value={email}
                  onChange={(event) => setEmail(event.target.value)}
                  placeholder="dailyshop2418@gmail.com"
                />
              </label>

              <label className="block">
                <span className="text-sm font-semibold text-slate-700">
                  Password
                </span>
                <input
                  className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                  type="password"
                  value={password}
                  onChange={(event) => setPassword(event.target.value)}
                  placeholder="Enter password"
                />
              </label>

              <button
                type="submit"
                className="inline-flex w-full items-center justify-center gap-2 rounded-2xl bg-[#1660E7] px-5 py-3 text-sm font-semibold text-white shadow-[0_14px_30px_rgba(22,96,231,0.24)] transition hover:bg-[#0F4DBA] disabled:cursor-not-allowed disabled:bg-slate-300"
                disabled={authBusy !== null}
              >
                {authBusy === authMode ? (
                  <>
                    <LoaderCircle className="h-4 w-4 animate-spin" />
                    Working
                  </>
                ) : authMode === "signin" ? (
                  "Sign in with email"
                ) : (
                  "Create admin account"
                )}
              </button>
            </form>

            <button
              type="button"
              className="mt-3 inline-flex w-full items-center justify-center rounded-2xl border border-slate-200 bg-slate-50 px-5 py-3 text-sm font-semibold text-slate-700 transition hover:border-slate-300 hover:bg-white disabled:cursor-not-allowed disabled:text-slate-400"
              onClick={handlePasswordReset}
              disabled={authBusy !== null}
            >
              {authBusy === "reset"
                ? "Sending reset email..."
                : "Forgot password"}
            </button>

            <button
              type="button"
              className="mt-3 inline-flex w-full items-center justify-center gap-2 rounded-2xl border border-slate-200 bg-white px-5 py-3 text-sm font-semibold text-slate-700 transition hover:border-slate-300 hover:bg-slate-50 disabled:cursor-not-allowed disabled:text-slate-400"
              onClick={handleGoogleLogin}
              disabled={authBusy !== null}
            >
              {authBusy === "google" ? (
                <>
                  <LoaderCircle className="h-4 w-4 animate-spin" />
                  Opening Google
                </>
              ) : (
                <>
                  <Sparkles className="h-4 w-4 text-[#1660E7]" />
                  Continue with Google
                </>
              )}
            </button>

            <div className="mt-5 rounded-[24px] border border-slate-200 bg-slate-50 p-4 text-sm text-slate-600">
              <p className="font-semibold text-slate-900">Support account</p>
              <p className="mt-2">{supportEmail}</p>
              <p>{supportPhone}</p>
            </div>

            <div className="mt-4">
              <NoticeBanner notice={authNotice} />
            </div>
          </section>
        </div>
      </main>
    );
  }

  if (!hasAdminAccess) {
    return (
      <main className="flex min-h-screen items-center justify-center bg-[radial-gradient(circle_at_top_left,_rgba(22,96,231,0.10),_transparent_30%),radial-gradient(circle_at_bottom_right,_rgba(245,124,0,0.10),_transparent_28%),#f4f7fb] px-4">
        <div className="max-w-xl rounded-[32px] border border-white/80 bg-white/92 p-6 shadow-[0_24px_60px_rgba(15,23,42,0.12)]">
          <div className="flex items-center gap-3">
            <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-rose-100 text-rose-700">
              <AlertCircle className="h-6 w-6" />
            </div>
            <div>
              <p className="text-2xl font-black tracking-tight text-[#101a2d]">
                This account is not an admin yet
              </p>
              <p className="mt-1 text-sm text-slate-600">
                Sign in with an allowlisted email or set the Firestore user role
                to <code>admin</code>.
              </p>
            </div>
          </div>

          <div className="mt-6 rounded-[24px] border border-slate-200 bg-slate-50 p-5 text-sm text-slate-600">
            <p className="font-semibold text-slate-900">Signed in as</p>
            <p className="mt-2">{currentUser.email ?? "Unknown email"}</p>
            <p className="mt-1">Current role: {profile?.role ?? "customer"}</p>
          </div>

          <div className="mt-6 flex flex-wrap gap-3">
            <button
              type="button"
              className="inline-flex items-center justify-center gap-2 rounded-2xl bg-[#101a2d] px-5 py-3 text-sm font-semibold text-white"
              onClick={handleSignOut}
            >
              <LogOut className="h-4 w-4" />
              Sign out
            </button>
          </div>
        </div>
      </main>
    );
  }

  return (
    <main className="min-h-screen bg-[radial-gradient(circle_at_top_left,_rgba(22,96,231,0.10),_transparent_30%),radial-gradient(circle_at_bottom_right,_rgba(245,124,0,0.10),_transparent_28%),#f4f7fb] px-4 py-6 text-slate-900 md:px-6 xl:px-8">
      <div className="mx-auto grid max-w-[1560px] gap-6 xl:grid-cols-[280px_minmax(0,1fr)]">
        <aside className="rounded-[30px] border border-white/80 bg-[#101a2d] p-5 text-white shadow-[0_20px_60px_rgba(16,26,45,0.25)] xl:sticky xl:top-6 xl:h-[calc(100vh-3rem)]">
          <div className="rounded-[24px] bg-white/8 p-4">
            <div className="flex items-center gap-3">
              <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-gradient-to-br from-[#f57c00] to-[#ffb25a] text-xl font-black text-white">
                DS
              </div>
              <div>
                <p className="text-lg font-extrabold tracking-tight">
                  Daily Shop
                </p>
                <p className="text-sm text-slate-300">Admin control room</p>
              </div>
            </div>

            <div className="mt-4 rounded-2xl bg-[#1660E7] px-4 py-3">
              <p className="text-xs uppercase tracking-[0.24em] text-blue-100">
                Logged in
              </p>
              <p className="mt-2 text-xl font-extrabold">
                {profile?.name || "Admin"}
              </p>
              <p className="mt-1 text-sm text-blue-100">
                {profile?.email || supportEmail}
              </p>
            </div>
          </div>

          <div className="mt-6 space-y-3">
            <div className="rounded-[22px] border border-white/10 bg-white/6 p-4">
              <div className="flex items-center gap-2 text-slate-200">
                <ShieldCheck className="h-4 w-4" />
                <span className="text-sm font-semibold">Admin role</span>
              </div>
              <p className="mt-2 text-sm text-slate-300">{profile?.role}</p>
              <p className="mt-1 text-xs text-slate-400">
                Last login: {formatDateTime(profile?.lastLoginAt ?? null)}
              </p>
            </div>

            <div className="rounded-[22px] border border-white/10 bg-white/6 p-4">
              <div className="flex items-center gap-2 text-slate-200">
                <Mail className="h-4 w-4" />
                <span className="text-sm font-semibold">Support desk</span>
              </div>
              <p className="mt-2 text-sm text-slate-300">{supportEmail}</p>
              <p className="text-sm text-slate-300">{supportPhone}</p>
            </div>

            <div className="rounded-[22px] border border-emerald-300/20 bg-emerald-400/10 p-4">
              <div className="flex items-center gap-2 text-emerald-200">
                <BadgeCheck className="h-4 w-4" />
                <span className="text-sm font-semibold">
                  Realtime sync active
                </span>
              </div>
              <p className="mt-2 text-sm text-emerald-100/90">
                Products update live from Firestore snapshots.
              </p>
            </div>
          </div>

          <button
            type="button"
            className="mt-6 inline-flex w-full items-center justify-center gap-2 rounded-2xl border border-white/12 bg-white/6 px-4 py-3 text-sm font-semibold text-white transition hover:bg-white/10"
            onClick={handleSignOut}
          >
            <LogOut className="h-4 w-4" />
            Sign out
          </button>
        </aside>

        <section className="space-y-6">
          <header className="rounded-[30px] border border-white/80 bg-white/92 p-5 shadow-[0_24px_60px_rgba(15,23,42,0.08)]">
            <div className="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
              <div className="max-w-3xl">
                <span className="inline-flex items-center rounded-full bg-[#EAF2FF] px-3 py-1 text-xs font-bold uppercase tracking-[0.22em] text-[#1552CE]">
                  Firebase Admin Panel
                </span>
                <h1 className="mt-3 text-3xl font-black tracking-tight text-[#101a2d] md:text-4xl">
                  Daily Shop catalog and order operations.
                </h1>
                <p className="mt-3 max-w-2xl text-sm leading-7 text-slate-600 md:text-[15px]">
                  This admin panel is now backed by Firebase Authentication and
                  Firestore. Use it to sign in, manage product listings, and
                  track real customer orders.
                </p>
              </div>

              <div className="grid gap-3 sm:grid-cols-2">
                <button
                  type="button"
                  className="inline-flex items-center justify-center gap-2 rounded-2xl bg-[#1660E7] px-5 py-3 text-sm font-semibold text-white shadow-[0_12px_28px_rgba(22,96,231,0.26)] transition hover:bg-[#0F4DBA]"
                  onClick={resetProductEditor}
                >
                  <PackagePlus className="h-4 w-4" />
                  New product
                </button>
                <button
                  type="button"
                  className="inline-flex items-center justify-center gap-2 rounded-2xl border border-slate-200 bg-white px-5 py-3 text-sm font-semibold text-slate-700 transition hover:border-slate-300 hover:bg-slate-50"
                  onClick={() => {
                    setCatalogQuery("");
                    setPageNotice(null);
                  }}
                >
                  <RefreshCcw className="h-4 w-4" />
                  Clear filters
                </button>
              </div>
            </div>

            <div className="mt-5">
              <div className="flex items-center gap-3 rounded-[24px] border border-slate-200 bg-slate-50 px-4 py-3">
                <Search className="h-4 w-4 text-slate-500" />
                <input
                  className="w-full border-0 bg-transparent text-sm text-slate-700 outline-none placeholder:text-slate-400"
                  value={catalogQuery}
                  onChange={(event) => setCatalogQuery(event.target.value)}
                  placeholder="Search products by name, slug, brand, category, or tag"
                />
              </div>
            </div>

            <div className="mt-5">
              <NoticeBanner notice={pageNotice} />
            </div>
          </header>

          <section className="grid gap-4 md:grid-cols-2 xl:grid-cols-3 2xl:grid-cols-7">
            <MetricCard
              label="Users"
              value={String(users.length)}
              detail={`${customerUsers} customers and ${adminUsers} admin accounts in Firestore`}
              accent="from-[#0EA5E9] to-[#0369A1]"
              icon={Users}
            />
            <MetricCard
              label="Products"
              value={String(products.length)}
              detail={`${activeProducts} live products across the current Firestore catalog`}
              accent="from-[#1660E7] to-[#0F4DBA]"
              icon={Box}
            />
            <MetricCard
              label="Live products"
              value={String(activeProducts)}
              detail="Products currently visible to customers in the app"
              accent="from-[#F57C00] to-[#D95E0B]"
              icon={BadgeCheck}
            />
            <MetricCard
              label="Draft products"
              value={String(draftProducts)}
              detail="Products saved in admin but hidden from the customer app"
              accent="from-[#2E7D32] to-[#1B5E20]"
              icon={PencilLine}
            />
            <MetricCard
              label="Filtered view"
              value={String(filteredProducts.length)}
              detail="Products matching the current search and category filters"
              accent="from-[#1F2A44] to-[#121A2B]"
              icon={Search}
            />
            <MetricCard
              label="Orders"
              value={String(orders.length)}
              detail="Real Firestore orders placed from the customer app"
              accent="from-[#7C3AED] to-[#5B21B6]"
              icon={PackagePlus}
            />
            <MetricCard
              label="Revenue"
              value={formatCurrency(totalRevenue)}
              detail={`${pendingOrders} open orders still being processed`}
              accent="from-[#0F766E] to-[#115E59]"
              icon={BadgeCheck}
            />
          </section>

          <article className="rounded-[30px] border border-white/80 bg-white/92 p-5 shadow-[0_24px_60px_rgba(15,23,42,0.08)]">
            <div className="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
              <div>
                <div className="inline-flex items-center gap-2 rounded-full bg-[#EAF2FF] px-3 py-1 text-xs font-bold uppercase tracking-[0.18em] text-[#1552CE]">
                  <Users className="h-4 w-4" />
                  Users
                </div>
                <h2 className="mt-3 text-2xl font-black tracking-tight text-[#101a2d]">
                  Customer users
                </h2>
                <p className="mt-2 max-w-2xl text-sm leading-6 text-slate-600">
                  Live profiles from the <code>users</code> collection. New
                  phone, Google, and email sign-ins are saved here so customer
                  support can identify shoppers quickly.
                </p>
              </div>

              <div className="grid min-w-full gap-3 sm:grid-cols-3 lg:min-w-[460px]">
                <div className="rounded-2xl border border-slate-200 bg-slate-50 p-4">
                  <p className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
                    Total users
                  </p>
                  <p className="mt-2 text-2xl font-black text-[#101a2d]">
                    {usersLoading ? "..." : users.length}
                  </p>
                </div>

                <div className="rounded-2xl border border-slate-200 bg-slate-50 p-4">
                  <p className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
                    Customers
                  </p>
                  <p className="mt-2 text-2xl font-black text-[#101a2d]">
                    {usersLoading ? "..." : customerUsers}
                  </p>
                </div>

                <div className="rounded-2xl border border-slate-200 bg-slate-50 p-4">
                  <p className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
                    Phone users
                  </p>
                  <p className="mt-2 text-2xl font-black text-[#101a2d]">
                    {usersLoading ? "..." : usersWithPhone}
                  </p>
                </div>
              </div>
            </div>

            <div className="mt-5 overflow-hidden rounded-[26px] border border-slate-200 bg-white">
              {usersLoading ? (
                <div className="flex items-center gap-3 px-5 py-6 text-sm font-semibold text-slate-600">
                  <LoaderCircle className="h-4 w-4 animate-spin text-[#1660E7]" />
                  Loading users from Firestore
                </div>
              ) : users.length === 0 ? (
                <div className="px-5 py-8 text-sm leading-6 text-slate-600">
                  No user profiles found yet. Sign in once from the customer app
                  with phone, Google, or email, then refresh this panel.
                </div>
              ) : (
                <div className="overflow-x-auto">
                  <table className="min-w-full divide-y divide-slate-200 text-left text-sm">
                    <thead className="bg-slate-50 text-xs uppercase tracking-[0.16em] text-slate-500">
                      <tr>
                        <th className="px-5 py-4 font-bold">User</th>
                        <th className="px-5 py-4 font-bold">Contact</th>
                        <th className="px-5 py-4 font-bold">Role</th>
                        <th className="px-5 py-4 font-bold">Last login</th>
                        <th className="px-5 py-4 font-bold">UID</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {users.map((user) => (
                        <tr key={user.uid} className="align-top">
                          <td className="px-5 py-4">
                            <div className="flex items-center gap-3">
                              {user.photoUrl ? (
                                <img
                                  className="h-11 w-11 rounded-2xl object-cover"
                                  src={user.photoUrl}
                                  alt=""
                                />
                              ) : (
                                <div className="flex h-11 w-11 items-center justify-center rounded-2xl bg-[#EAF2FF] text-[#1660E7]">
                                  <UserRound className="h-5 w-5" />
                                </div>
                              )}
                              <div>
                                <p className="font-black text-[#101a2d]">
                                  {user.name}
                                </p>
                                <p className="mt-1 text-xs text-slate-500">
                                  {user.provider || "Firebase Auth"}
                                </p>
                              </div>
                            </div>
                          </td>
                          <td className="px-5 py-4">
                            <div className="space-y-2 text-slate-700">
                              <div className="flex items-center gap-2">
                                <Mail className="h-4 w-4 text-slate-400" />
                                <span>{user.email || "No email"}</span>
                              </div>
                              <div className="flex items-center gap-2">
                                <Phone className="h-4 w-4 text-slate-400" />
                                <span>{user.phone || "No phone"}</span>
                              </div>
                            </div>
                          </td>
                          <td className="px-5 py-4">
                            <span className="inline-flex rounded-full bg-slate-100 px-3 py-1 text-xs font-bold uppercase tracking-[0.14em] text-slate-700">
                              {user.role || "customer"}
                            </span>
                          </td>
                          <td className="px-5 py-4 text-slate-600">
                            {formatDateTime(
                              user.lastLoginAt ??
                                user.updatedAt ??
                                user.createdAt,
                            )}
                          </td>
                          <td className="max-w-[220px] px-5 py-4">
                            <span className="block truncate font-mono text-xs text-slate-500">
                              {user.uid}
                            </span>
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          </article>

          <article className="rounded-[30px] border border-white/80 bg-white/92 p-5 shadow-[0_24px_60px_rgba(15,23,42,0.08)]">
            <div className="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
              <div>
                <div className="inline-flex items-center gap-2 rounded-full bg-[#EAF2FF] px-3 py-1 text-xs font-bold uppercase tracking-[0.18em] text-[#1552CE]">
                  <Truck className="h-4 w-4" />
                  Delivery settings
                </div>
                <h2 className="mt-3 text-2xl font-black tracking-tight text-[#101a2d]">
                  Shipping charges
                </h2>
                <p className="mt-2 max-w-2xl text-sm leading-6 text-slate-600">
                  Edit the delivery charge and free-shipping limit here. The
                  customer app cart total and home delivery badge use the same
                  Firestore setting.
                </p>
              </div>

              <div className="rounded-2xl border border-slate-200 bg-slate-50 px-4 py-3 text-sm text-slate-600">
                <span className="block text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
                  Last update
                </span>
                <span className="mt-1 block font-semibold text-slate-800">
                  {commerceSettingsLoading
                    ? "Loading..."
                    : formatDateTime(commerceSettings.updatedAt)}
                </span>
              </div>
            </div>

            <div className="mt-5">
              <NoticeBanner notice={commerceSettingsNotice} />
            </div>

            <form
              className="mt-5 grid gap-4 lg:grid-cols-4"
              onSubmit={handleCommerceSettingsSubmit}
            >
              <label className="block">
                <span className="text-sm font-semibold text-slate-700">
                  Shipping charge
                </span>
                <input
                  inputMode="decimal"
                  className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                  value={commerceSettingsForm.shippingCharge}
                  onChange={(event) =>
                    updateCommerceSettingsField(
                      "shippingCharge",
                      event.target.value,
                    )
                  }
                  placeholder="49"
                  disabled={commerceSettingsBusy}
                />
              </label>

              <label className="block">
                <span className="text-sm font-semibold text-slate-700">
                  Free shipping above
                </span>
                <input
                  inputMode="decimal"
                  className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                  value={commerceSettingsForm.freeShippingMinimum}
                  onChange={(event) =>
                    updateCommerceSettingsField(
                      "freeShippingMinimum",
                      event.target.value,
                    )
                  }
                  placeholder="799"
                  disabled={commerceSettingsBusy}
                />
              </label>

              <label className="block">
                <span className="text-sm font-semibold text-slate-700">
                  Pay-on-delivery fee
                </span>
                <input
                  inputMode="decimal"
                  className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                  value={commerceSettingsForm.codFee}
                  onChange={(event) =>
                    updateCommerceSettingsField("codFee", event.target.value)
                  }
                  placeholder="0"
                  disabled={commerceSettingsBusy}
                />
              </label>

              <label className="block lg:col-span-2">
                <span className="text-sm font-semibold text-slate-700">
                  Payment server URL
                </span>
                <input
                  className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                  value={commerceSettingsForm.paymentServerUrl}
                  onChange={(event) =>
                    updateCommerceSettingsField(
                      "paymentServerUrl",
                      event.target.value,
                    )
                  }
                  placeholder="https://your-payment-api.example.com"
                  disabled={commerceSettingsBusy}
                />
                <span className="mt-2 block text-xs leading-5 text-slate-500">
                  Optional for online payment. Paste only the deployed public
                  HTTPS base URL, for example
                  https://asia-south1-daily-shop-11fe0.cloudfunctions.net/api.
                  To test it, open /create-order on that domain; it must show a
                  Daily Shop JSON message.
                </span>
              </label>

              <button
                type="submit"
                className="inline-flex items-center justify-center gap-2 self-end rounded-2xl bg-[#1660E7] px-5 py-3 text-sm font-semibold text-white shadow-[0_14px_30px_rgba(22,96,231,0.24)] transition hover:bg-[#0F4DBA] disabled:cursor-not-allowed disabled:bg-slate-300 lg:col-span-2 lg:justify-self-start"
                disabled={commerceSettingsBusy}
              >
                {commerceSettingsBusy ? (
                  <>
                    <LoaderCircle className="h-4 w-4 animate-spin" />
                    Saving
                  </>
                ) : (
                  <>
                    <Save className="h-4 w-4" />
                    Save charges
                  </>
                )}
              </button>
            </form>

            <div className="mt-5 grid gap-3 md:grid-cols-4">
              <div className="rounded-2xl border border-slate-200 bg-slate-50 p-4">
                <p className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
                  Current delivery
                </p>
                <p className="mt-2 text-2xl font-black text-[#101a2d]">
                  {formatCurrency(
                    commerceSettings.shippingCharge,
                    commerceSettings.currency,
                  )}
                </p>
              </div>

              <div className="rounded-2xl border border-slate-200 bg-slate-50 p-4">
                <p className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
                  Free shipping
                </p>
                <p className="mt-2 text-2xl font-black text-[#101a2d]">
                  {commerceSettings.freeShippingMinimum > 0
                    ? `Above ${formatCurrency(
                        commerceSettings.freeShippingMinimum,
                        commerceSettings.currency,
                      )}`
                    : "Always free"}
                </p>
              </div>

              <div className="rounded-2xl border border-slate-200 bg-slate-50 p-4">
                <p className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
                  Pay-on-delivery fee
                </p>
                <p className="mt-2 text-2xl font-black text-[#101a2d]">
                  {formatCurrency(
                    commerceSettings.codFee,
                    commerceSettings.currency,
                  )}
                </p>
              </div>

              <div className="rounded-2xl border border-slate-200 bg-slate-50 p-4">
                <p className="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500">
                  Payment server
                </p>
                <p className="mt-2 break-all text-sm font-black leading-6 text-[#101a2d]">
                  {commerceSettings.paymentServerUrl || "Not set"}
                </p>
              </div>
            </div>
          </article>

          <section className="grid gap-6 2xl:grid-cols-[minmax(0,0.95fr)_minmax(0,1.05fr)]">
            <article className="rounded-[30px] border border-white/80 bg-white/92 p-5 shadow-[0_24px_60px_rgba(15,23,42,0.08)]">
              <div className="flex items-start justify-between gap-3">
                <div>
                  <p className="text-2xl font-black tracking-tight text-[#101a2d]">
                    {editingProductId ? "Edit product" : "Add product"}
                  </p>
                  <p className="mt-2 text-sm leading-6 text-slate-600">
                    This form writes directly to the <code>products</code>{" "}
                    collection in Firestore.
                  </p>
                </div>
                {editingProductId ? (
                  <button
                    type="button"
                    className="rounded-2xl border border-slate-200 px-4 py-2 text-sm font-semibold text-slate-700 transition hover:bg-slate-50"
                    onClick={resetProductEditor}
                  >
                    Reset
                  </button>
                ) : null}
              </div>

              <div className="mt-5">
                <NoticeBanner notice={productNotice} />
              </div>

              <form className="mt-5 grid gap-4" onSubmit={handleProductSubmit}>
                <div className="grid gap-4 md:grid-cols-2">
                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Product name
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.name}
                      onChange={(event) =>
                        updateProductField("name", event.target.value)
                      }
                      placeholder="Urban Ease Overshirt"
                    />
                  </label>

                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Slug
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.slug}
                      onChange={(event) => {
                        setSlugTouched(true);
                        updateProductField("slug", event.target.value);
                      }}
                      placeholder="urban-ease-overshirt"
                    />
                  </label>
                </div>

                <label className="block">
                  <span className="text-sm font-semibold text-slate-700">
                    Description
                  </span>
                  <textarea
                    className="mt-2 min-h-[110px] w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                    value={productForm.description}
                    onChange={(event) =>
                      updateProductField("description", event.target.value)
                    }
                    placeholder="Write a short product description for the customer app."
                  />
                </label>

                <div className="grid gap-4 md:grid-cols-2">
                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Primary category
                    </span>
                    <select
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.categoryId}
                      onChange={(event) =>
                        updateProductField("categoryId", event.target.value)
                      }
                    >
                      {productCategoryOptions.map((category) => (
                        <option key={category.id} value={category.id}>
                          {category.label}
                        </option>
                      ))}
                    </select>
                  </label>

                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Sub category
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.subCategory}
                      onChange={(event) =>
                        updateProductField("subCategory", event.target.value)
                      }
                      placeholder="T-shirts, Sneakers, Bedsheets"
                    />
                  </label>
                </div>

                <div className="grid gap-4 md:grid-cols-3">
                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Extra categories / collections
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.categoryIds}
                      onChange={(event) =>
                        updateProductField("categoryIds", event.target.value)
                      }
                      placeholder="summer-drop, best-sellers"
                    />
                  </label>

                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Brand
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.brand}
                      onChange={(event) =>
                        updateProductField("brand", event.target.value)
                      }
                      placeholder="Daily Shop"
                    />
                  </label>

                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      SKU / product code
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.sku}
                      onChange={(event) =>
                        updateProductField("sku", event.target.value)
                      }
                      placeholder="DS-MEN-001"
                    />
                  </label>
                </div>

                <div className="grid gap-4 md:grid-cols-3">
                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Base price
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.basePrice}
                      onChange={(event) =>
                        updateProductField("basePrice", event.target.value)
                      }
                      placeholder="899"
                    />
                  </label>

                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Sale price
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.salePrice}
                      onChange={(event) =>
                        updateProductField("salePrice", event.target.value)
                      }
                      placeholder="749"
                    />
                  </label>

                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Currency
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.currency}
                      onChange={(event) =>
                        updateProductField(
                          "currency",
                          event.target.value.toUpperCase(),
                        )
                      }
                      placeholder="INR"
                    />
                  </label>
                </div>

                <div className="grid gap-4 md:grid-cols-3">
                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Sale alert badge
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.saleAlert}
                      onChange={(event) =>
                        updateProductField("saleAlert", event.target.value)
                      }
                      placeholder="Limited deal, New arrival, 40% off"
                    />
                  </label>

                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Sale ends on
                    </span>
                    <input
                      type="date"
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.saleEndsAt}
                      onChange={(event) =>
                        updateProductField("saleEndsAt", event.target.value)
                      }
                    />
                  </label>

                  <label className="flex items-center justify-between rounded-2xl border border-orange-100 bg-orange-50 px-4 py-3">
                    <div>
                      <span className="text-sm font-semibold text-slate-800">
                        Featured on home
                      </span>
                      <p className="mt-1 text-xs text-slate-500">
                        Mark this product for priority sections and offers.
                      </p>
                    </div>
                    <input
                      type="checkbox"
                      className="h-5 w-5 rounded border-slate-300"
                      checked={productForm.isFeatured}
                      onChange={(event) =>
                        updateProductField("isFeatured", event.target.checked)
                      }
                    />
                  </label>
                </div>

                <div className="grid gap-4 md:grid-cols-[minmax(0,1.35fr)_minmax(0,0.85fr)_minmax(0,0.8fr)]">
                  <div className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Colors
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.colors}
                      onChange={(event) =>
                        updateProductField("colors", event.target.value)
                      }
                      placeholder="Black, Olive #64733E, Sky Blue #38BDF8"
                    />
                    <p className="mt-2 text-xs leading-5 text-slate-500">
                      Add color names or name + hex. Example: Olive #64733E,
                      Sky Blue #38BDF8.
                    </p>
                    <div className="mt-3 flex flex-wrap gap-2">
                      {productColorOptions.length > 0 ? (
                        productColorOptions.map((option) => (
                          <span
                            key={`${option.name}-${option.hex}`}
                            className="inline-flex items-center gap-2 rounded-full border border-slate-200 bg-white px-3 py-1.5 text-xs font-semibold text-slate-700"
                          >
                            <span
                              className="h-4 w-4 rounded-full border border-slate-200 shadow-inner"
                              style={{
                                backgroundColor: option.hex || "#E2E8F0",
                              }}
                            />
                            {option.name}
                          </span>
                        ))
                      ) : (
                        <span className="text-xs text-slate-400">
                          No colors added yet.
                        </span>
                      )}
                    </div>
                    <div className="mt-3 flex flex-wrap gap-2">
                      {quickProductColors.map((option) => (
                        <button
                          key={option.name}
                          type="button"
                          className="inline-flex items-center gap-2 rounded-full border border-slate-200 bg-slate-50 px-3 py-1.5 text-xs font-semibold text-slate-700 transition hover:border-[#1660E7] hover:bg-blue-50"
                          onClick={() =>
                            updateProductField(
                              "colors",
                              appendProductColorToken(
                                productForm.colors,
                                option,
                              ),
                            )
                          }
                        >
                          <span
                            className="h-4 w-4 rounded-full border border-slate-200"
                            style={{ backgroundColor: option.hex }}
                          />
                          {option.name}
                        </button>
                      ))}
                    </div>
                  </div>

                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Sizes / variants
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.sizes}
                      onChange={(event) =>
                        updateProductField("sizes", event.target.value)
                      }
                      placeholder="S, M, L, XL or 6, 7, 8"
                    />
                  </label>

                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Stock quantity
                    </span>
                    <input
                      inputMode="numeric"
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.stockQuantity}
                      onChange={(event) =>
                        updateProductField("stockQuantity", event.target.value)
                      }
                      placeholder="25"
                    />
                  </label>
                </div>

                <label className="block">
                  <div className="flex flex-col gap-4 rounded-[28px] border border-slate-200 bg-gradient-to-b from-slate-50 to-white p-4 shadow-[0_18px_40px_rgba(15,23,42,0.04)]">
                    <div className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
                      <div>
                        <span className="text-sm font-semibold text-slate-700">
                          Images
                        </span>
                        <p className="mt-1 text-xs leading-5 text-slate-500">
                          Drag and drop product photos, browse files, or paste
                          direct image links.
                        </p>
                      </div>

                      <div className="flex flex-wrap gap-2">
                        <button
                          type="button"
                          className="inline-flex items-center justify-center gap-2 rounded-2xl bg-[#101a2d] px-4 py-2.5 text-sm font-semibold text-white transition hover:bg-[#1a2742] disabled:cursor-not-allowed disabled:bg-slate-300"
                          onClick={(event) => {
                            event.stopPropagation();
                            openProductImagePicker();
                          }}
                          disabled={imageUploadBusy}
                        >
                          {imageUploadBusy ? (
                            <>
                              <LoaderCircle className="h-4 w-4 animate-spin" />
                              Uploading
                            </>
                          ) : (
                            <>
                              <PackagePlus className="h-4 w-4" />
                              Add image
                            </>
                          )}
                        </button>

                        <button
                          type="button"
                          className="inline-flex items-center justify-center rounded-2xl border border-slate-200 bg-white px-4 py-2.5 text-sm font-semibold text-slate-700 transition hover:border-slate-300 hover:bg-slate-50"
                          onClick={(event) => {
                            event.stopPropagation();
                            updateProductField("imageUrls", "");
                          }}
                        >
                          Clear images
                        </button>
                      </div>
                    </div>

                    <div
                      role="button"
                      tabIndex={0}
                      aria-label="Upload product images"
                      onClick={openProductImagePicker}
                      onKeyDown={handleImageZoneKeyDown}
                      onDragEnter={handleImageDragEnter}
                      onDragOver={handleImageDragOver}
                      onDragLeave={handleImageDragLeave}
                      onDrop={handleImageDrop}
                      className={`flex flex-col gap-4 rounded-[24px] border-2 border-dashed px-5 py-5 outline-none transition sm:flex-row sm:items-center sm:justify-between ${
                        isImageDropActive
                          ? "border-[#1660E7] bg-[#EAF2FF]"
                          : "border-slate-200 bg-white hover:border-[#9FB8F6] hover:bg-[#F7FAFF]"
                      } ${imageUploadBusy ? "cursor-wait opacity-80" : "cursor-pointer"}`}
                    >
                      <div className="flex items-start gap-4">
                        <div
                          className={`flex h-14 w-14 flex-none items-center justify-center rounded-2xl ${
                            isImageDropActive
                              ? "bg-[#1660E7] text-white"
                              : "bg-slate-100 text-slate-600"
                          }`}
                        >
                          {imageUploadBusy ? (
                            <LoaderCircle className="h-6 w-6 animate-spin" />
                          ) : (
                            <PackagePlus className="h-6 w-6" />
                          )}
                        </div>

                        <div>
                          <p className="text-base font-semibold text-slate-900">
                            {isImageDropActive
                              ? "Drop images to upload"
                              : "Drag and drop product photos here"}
                          </p>
                          <p className="mt-1 max-w-xl text-sm leading-6 text-slate-500">
                            PNG, JPG, or WebP. Large photos are optimized before
                            upload so Firebase Storage does not time out.
                            {editingProductId
                              ? " Images are saved to this product immediately."
                              : " Upload first, then click Publish product after entering the details."}
                          </p>
                          <p className="mt-2 text-xs font-medium uppercase tracking-[0.18em] text-slate-400">
                            {imageUploadProgress ||
                              (productImageUrls.length > 0
                                ? `${productImageUrls.length} image${productImageUrls.length === 1 ? "" : "s"} ready`
                                : "No images added yet")}
                          </p>
                        </div>
                      </div>

                      <div className="flex flex-wrap gap-2">
                        <button
                          type="button"
                          className="inline-flex items-center justify-center rounded-2xl border border-slate-200 bg-white px-4 py-2.5 text-sm font-semibold text-slate-700 transition hover:border-slate-300 hover:bg-slate-50"
                          onClick={(event) => {
                            event.stopPropagation();
                            openProductImagePicker();
                          }}
                          disabled={imageUploadBusy}
                        >
                          Browse files
                        </button>
                      </div>
                    </div>

                    <input
                      ref={imageInputRef}
                      type="file"
                      accept="image/*"
                      multiple
                      className="hidden"
                      onChange={handleProductImageUpload}
                    />

                    <textarea
                      className="min-h-[92px] w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.imageUrls}
                      onChange={(event) =>
                        updateProductField("imageUrls", event.target.value)
                      }
                      placeholder="https://..., https://..."
                    />

                    {productImageUrls.length > 0 ? (
                      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
                        {productImageUrls.map((url, index) => (
                          <div
                            key={`${url}-${index}`}
                            className="overflow-hidden rounded-2xl border border-slate-200 bg-white"
                          >
                            <div className="aspect-[4/3] overflow-hidden bg-slate-100">
                              <img
                                src={url}
                                alt={`Product image ${index + 1}`}
                                className="h-full w-full object-cover"
                              />
                            </div>
                            <div className="flex items-center justify-between gap-2 px-3 py-2">
                              <p className="truncate text-xs font-medium text-slate-600">
                                Image {index + 1}
                              </p>
                              <button
                                type="button"
                                className="rounded-full bg-rose-50 px-2.5 py-1 text-xs font-semibold text-rose-700 transition hover:bg-rose-100"
                                onClick={() => removeProductImage(index)}
                              >
                                Remove
                              </button>
                            </div>
                          </div>
                        ))}
                      </div>
                    ) : null}
                  </div>
                </label>

                <label className="block rounded-[24px] border border-orange-100 bg-orange-50/60 p-4">
                  <span className="text-sm font-bold text-slate-800">
                    Variant price rows
                  </span>
                  <p className="mt-1 text-xs leading-5 text-slate-600">
                    Add one row for every selectable option. Format: Option |
                    Color optional | Sale price | MRP | Stock.
                  </p>
                  <textarea
                    className="mt-3 min-h-[132px] w-full rounded-2xl border border-orange-100 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                    value={productForm.variantRows}
                    onChange={(event) =>
                      updateProductField("variantRows", event.target.value)
                    }
                    placeholder={
                      "250g | 149 | 199 | 20\n500g | 249 | 299 | 15\nM | Black | 299 | 499 | 8"
                    }
                  />
                  <p className="mt-2 text-xs leading-5 text-slate-500">
                    Pickles: 250g | 149 | 199 | 20. Clothes: M | Black | 299 |
                    499 | 8.
                  </p>
                </label>

                <div className="grid gap-4 md:grid-cols-2">
                  <label className="block">
                    <span className="text-sm font-semibold text-slate-700">
                      Tags (comma separated)
                    </span>
                    <input
                      className="mt-2 w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                      value={productForm.tags}
                      onChange={(event) =>
                        updateProductField("tags", event.target.value)
                      }
                      placeholder="new, bestseller, premium"
                    />
                  </label>

                  <label className="flex items-center justify-between rounded-2xl border border-slate-200 bg-slate-50 px-4 py-3">
                    <div>
                      <span className="text-sm font-semibold text-slate-700">
                        Product visibility
                      </span>
                      <p className="mt-1 text-xs text-slate-500">
                        Keep this on to publish the product in the customer app.
                      </p>
                    </div>
                    <input
                      type="checkbox"
                      className="h-5 w-5 rounded border-slate-300"
                      checked={productForm.isActive}
                      onChange={(event) =>
                        updateProductField("isActive", event.target.checked)
                      }
                    />
                  </label>
                </div>

                <label className="block">
                  <span className="text-sm font-semibold text-slate-700">
                    Variant summary
                  </span>
                  <textarea
                    className="mt-2 min-h-[92px] w-full rounded-2xl border border-slate-200 bg-white px-4 py-3 text-sm outline-none transition focus:border-[#1660E7]"
                    value={productForm.variantSummary}
                    onChange={(event) =>
                      updateProductField("variantSummary", event.target.value)
                    }
                    placeholder="Auto-filled from variant rows, or write: 250g, 500g | Black, Blue | stock tracked"
                  />
                </label>

                <div className="flex flex-wrap gap-3">
                  <button
                    type="submit"
                    className="inline-flex items-center justify-center gap-2 rounded-2xl bg-[#1660E7] px-5 py-3 text-sm font-semibold text-white shadow-[0_14px_30px_rgba(22,96,231,0.24)] transition hover:bg-[#0F4DBA] disabled:cursor-not-allowed disabled:bg-slate-300"
                    disabled={productBusy}
                  >
                    {productBusy ? (
                      <>
                        <LoaderCircle className="h-4 w-4 animate-spin" />
                        Saving
                      </>
                    ) : editingProductId ? (
                      <>
                        <PencilLine className="h-4 w-4" />
                        Update product
                      </>
                    ) : (
                      <>
                        <PackagePlus className="h-4 w-4" />
                        Publish product
                      </>
                    )}
                  </button>

                  <button
                    type="button"
                    className="inline-flex items-center justify-center gap-2 rounded-2xl border border-slate-200 bg-white px-5 py-3 text-sm font-semibold text-slate-700 transition hover:border-slate-300 hover:bg-slate-50"
                    onClick={resetProductEditor}
                  >
                    <RefreshCcw className="h-4 w-4" />
                    Clear form
                  </button>
                </div>
              </form>
            </article>

            <article className="rounded-[30px] border border-white/80 bg-white/92 p-5 shadow-[0_24px_60px_rgba(15,23,42,0.08)]">
              <div className="flex flex-col gap-3 md:flex-row md:items-start md:justify-between">
                <div>
                  <p className="text-2xl font-black tracking-tight text-[#101a2d]">
                    Live catalog
                  </p>
                  <p className="mt-2 text-sm leading-6 text-slate-600">
                    Firestore products with edit actions, pricing, and
                    visibility state.
                  </p>
                </div>
                <div className="rounded-2xl bg-[#F6F8FC] px-4 py-3 text-sm text-slate-600">
                  <p className="font-semibold text-slate-900">
                    {filteredProducts.length} results
                  </p>
                  <p className="mt-1">Loaded from the products collection</p>
                </div>
              </div>

              <div className="mt-5 overflow-x-auto rounded-[24px] border border-slate-200 bg-white">
                <div className="min-w-[900px]">
                  <div className="grid grid-cols-[minmax(0,1.2fr)_110px_160px_120px_120px_92px] gap-3 bg-[#F7F9FC] px-4 py-3 text-xs font-bold uppercase tracking-[0.18em] text-slate-500">
                    <span>Product</span>
                    <span>Price</span>
                    <span>Categories</span>
                    <span>Updated</span>
                    <span>Status</span>
                    <span>Action</span>
                  </div>

                  {productsLoading ? (
                    <div className="flex items-center justify-center gap-3 px-4 py-12 text-sm text-slate-500">
                      <LoaderCircle className="h-4 w-4 animate-spin" />
                      Loading products from Firestore
                    </div>
                  ) : filteredProducts.length === 0 ? (
                    <div className="px-4 py-12 text-center text-sm text-slate-500">
                      No products match the current filters yet.
                    </div>
                  ) : (
                    <div className="divide-y divide-slate-200">
                      {filteredProducts.map((product) => (
                        <div
                          key={product.id}
                          className="grid grid-cols-[minmax(0,1.2fr)_110px_160px_120px_120px_92px] gap-3 px-4 py-4 text-sm text-slate-700"
                        >
                          <div className="flex gap-3">
                            <div className="flex h-14 w-14 items-center justify-center overflow-hidden rounded-2xl bg-slate-100">
                              {product.imageUrls[0] ? (
                                // eslint-disable-next-line @next/next/no-img-element
                                <img
                                  src={product.imageUrls[0]}
                                  alt={product.name}
                                  className="h-full w-full object-cover"
                                />
                              ) : (
                                <div className="text-xs font-bold text-slate-400">
                                  No image
                                </div>
                              )}
                            </div>
                            <div className="min-w-0">
                              <p className="truncate font-bold text-slate-900">
                                {product.name}
                              </p>
                              <p className="mt-1 truncate text-xs text-slate-500">
                                {product.slug}
                              </p>
                              <p className="mt-2 truncate text-xs text-slate-500">
                                {product.brand || "No brand"} |{" "}
                                {product.sku || "No SKU"} | Stock{" "}
                                {product.stockQuantity || 0}
                              </p>
                              <p className="mt-1 truncate text-xs text-slate-500">
                                {product.saleAlert ||
                                  product.tags.join(", ") ||
                                  "No tags"}
                              </p>
                            </div>
                          </div>
                          <div>
                            <p className="font-semibold text-slate-900">
                              {formatCurrency(
                                product.salePrice,
                                product.currency,
                              )}
                            </p>
                            {product.salePrice !== product.basePrice ? (
                              <p className="mt-1 text-xs text-slate-500 line-through">
                                {formatCurrency(
                                  product.basePrice,
                                  product.currency,
                                )}
                              </p>
                            ) : null}
                          </div>
                          <p className="text-sm text-slate-600">
                            {product.categoryLabel}
                            {product.subCategory
                              ? ` / ${product.subCategory}`
                              : ""}
                          </p>
                          <p className="text-sm text-slate-600">
                            {formatDateTime(
                              product.updatedAt ?? product.createdAt,
                            )}
                          </p>
                          <span
                            className={`inline-flex h-fit w-fit items-center rounded-full px-3 py-1 text-xs font-semibold ${
                              product.isActive
                                ? "bg-[#E8F6EA] text-[#237230]"
                                : "bg-[#EEF2F8] text-[#4D5A70]"
                            }`}
                          >
                            {product.isActive
                              ? product.isFeatured
                                ? "Featured"
                                : "Live"
                              : "Draft"}
                          </span>
                          <button
                            type="button"
                            className="inline-flex items-center justify-center gap-2 rounded-2xl border border-slate-200 bg-white px-3 py-2 text-xs font-semibold text-slate-700 transition hover:border-slate-300 hover:bg-slate-50"
                            onClick={() => beginEditProduct(product)}
                          >
                            <PencilLine className="h-3.5 w-3.5" />
                            Edit
                          </button>
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              </div>
            </article>
          </section>

          <article className="rounded-[30px] border border-white/80 bg-white/92 p-5 shadow-[0_24px_60px_rgba(15,23,42,0.08)]">
            <div className="flex flex-col gap-3 md:flex-row md:items-start md:justify-between">
              <div>
                <p className="text-2xl font-black tracking-tight text-[#101a2d]">
                  Customer orders
                </p>
                <p className="mt-2 text-sm leading-6 text-slate-600">
                  Real orders written from the mobile app checkout flow.
                </p>
              </div>
              <div className="rounded-2xl bg-[#F6F8FC] px-4 py-3 text-sm text-slate-600">
                <p className="font-semibold text-slate-900">
                  {orders.length} total orders
                </p>
                <p className="mt-1">{pendingOrders} still open</p>
              </div>
            </div>

            <div className="mt-5 overflow-x-auto rounded-[24px] border border-slate-200 bg-white">
              <div className="min-w-[1180px]">
                <div className="grid grid-cols-[160px_minmax(0,1fr)_120px_120px_140px_170px] gap-3 bg-[#F7F9FC] px-4 py-3 text-xs font-bold uppercase tracking-[0.18em] text-slate-500">
                  <span>Order</span>
                  <span>Customer</span>
                  <span>Total</span>
                  <span>Payment</span>
                  <span>Status</span>
                  <span>Manage</span>
                </div>

                {ordersLoading ? (
                  <div className="flex items-center justify-center gap-3 px-4 py-12 text-sm text-slate-500">
                    <LoaderCircle className="h-4 w-4 animate-spin" />
                    Loading customer orders from Firestore
                  </div>
                ) : orders.length === 0 ? (
                  <div className="px-4 py-12 text-center text-sm text-slate-500">
                    No customer orders yet. Place a COD order in the app and it
                    will appear here.
                  </div>
                ) : (
                  <div className="divide-y divide-slate-200">
                    {orders.map((order) => (
                      <div
                        key={order.id}
                        className="px-4 py-4 text-sm text-slate-700"
                      >
                        <div className="grid grid-cols-[160px_minmax(0,1fr)_120px_120px_140px_170px] gap-3">
                          <div>
                            <p className="font-bold text-slate-900">
                              {order.orderNumber}
                            </p>
                            <p className="mt-1 text-xs text-slate-500">
                              {formatDateTime(order.createdAt)}
                            </p>
                          </div>
                          <div>
                            <p className="font-semibold text-slate-900">
                              {order.customerName}
                            </p>
                            <p className="mt-1 text-xs text-slate-500">
                              {order.customerPhone ||
                                order.customerEmail ||
                                "No contact"}
                            </p>
                            <p className="mt-2 text-xs text-slate-500">
                              {order.itemSummary}
                              {order.deliveryPincode
                                ? ` | Pincode ${order.deliveryPincode}`
                                : ""}
                            </p>
                          </div>
                          <div>
                            <p className="font-semibold text-slate-900">
                              {formatCurrency(order.grandTotal)}
                            </p>
                            <p className="mt-1 text-xs text-slate-500">
                              {order.itemCount} item
                              {order.itemCount === 1 ? "" : "s"}
                            </p>
                          </div>
                          <div>
                            <p className="font-semibold text-slate-900">
                              {order.paymentMethod}
                            </p>
                            <p className="mt-1 text-xs text-slate-500">
                              {order.paymentStatus}
                            </p>
                          </div>
                          <div>
                            <span
                              className={`inline-flex rounded-full px-3 py-1 text-xs font-semibold ${orderStatusTone(order.orderStatus)}`}
                            >
                              {order.orderStatus}
                            </span>
                            <p className="mt-2 text-xs text-slate-500">
                              {order.tracking.courierStatus ||
                                "Awaiting dispatch"}
                            </p>
                          </div>
                          <div>
                            <select
                              className="w-full rounded-2xl border border-slate-200 bg-white px-3 py-2 text-sm outline-none transition focus:border-[#1660E7]"
                              value={order.orderStatus}
                              onChange={(event) =>
                                handleOrderStatusChange(
                                  order,
                                  event.target.value,
                                )
                              }
                              disabled={
                                orderBusyId === order.id ||
                                deletingOrderId === order.id
                              }
                            >
                              <option value="Pending">Pending</option>
                              <option value="Confirmed">Confirmed</option>
                              <option value="Packed">Packed</option>
                              <option value="Shipped">Shipped</option>
                              <option value="Delivered">Delivered</option>
                              <option value="Cancelled">Cancelled</option>
                            </select>
                            <button
                              type="button"
                              className="mt-2 inline-flex w-full items-center justify-center gap-2 rounded-2xl border border-rose-200 bg-rose-50 px-3 py-2 text-xs font-bold text-rose-700 transition hover:border-rose-300 hover:bg-rose-100 disabled:cursor-not-allowed disabled:opacity-60"
                              onClick={() => void handleOrderDelete(order)}
                              disabled={
                                orderBusyId === order.id ||
                                deletingOrderId === order.id
                              }
                            >
                              {deletingOrderId === order.id ? (
                                <LoaderCircle className="h-3.5 w-3.5 animate-spin" />
                              ) : (
                                <Trash2 className="h-3.5 w-3.5" />
                              )}
                              {deletingOrderId === order.id
                                ? "Deleting"
                                : "Delete order"}
                            </button>
                          </div>
                        </div>

                        <OrderTrackingEditor
                          key={[
                            order.id,
                            order.tracking.lastUpdatedAt?.getTime() ?? 0,
                            order.tracking.courierPartner,
                            order.tracking.trackingNumber,
                            order.tracking.courierStatus,
                            order.tracking.statusNote,
                            order.tracking.trackingUrl,
                          ].join("|")}
                          order={order}
                          busy={orderBusyId === order.id}
                          onSave={handleTrackingSave}
                        />
                      </div>
                    ))}
                  </div>
                )}
              </div>
            </div>
          </article>
        </section>
      </div>
    </main>
  );
}
