export type AdminMetric = {
  label: string;
  value: string;
  detail: string;
  tone: "blue" | "orange" | "green" | "slate";
};

export type AdminCategory = {
  title: string;
  products: number;
  trend: string;
};

export type AdminProduct = {
  name: string;
  sku: string;
  category: string;
  price: string;
  stock: number;
  status: "Live" | "Low stock" | "Draft";
};

export type AdminOrder = {
  id: string;
  customer: string;
  items: string;
  total: string;
  payment: "COD" | "Razorpay" | "UPI";
  status: "Packed" | "Ready to ship" | "Pending" | "Return requested";
};

export type AdminCampaign = {
  title: string;
  subtitle: string;
  impact: string;
  accent: "blue" | "orange" | "green";
};

export type AdminReview = {
  customer: string;
  product: string;
  rating: string;
  note: string;
};

export type AdminTask = {
  title: string;
  owner: string;
  due: string;
  priority: "High" | "Medium";
};

export const adminMetrics: AdminMetric[] = [
  {
    label: "Orders today",
    value: "48",
    detail: "11 need courier handoff before 6 PM",
    tone: "blue",
  },
  {
    label: "Gross sales",
    value: "Rs 38.4K",
    detail: "UPI and COD are the strongest channels",
    tone: "orange",
  },
  {
    label: "Low stock alerts",
    value: "07",
    detail: "Footwear and anime figures need restock",
    tone: "green",
  },
  {
    label: "Pending actions",
    value: "13",
    detail: "Returns, reviews, and banner approvals",
    tone: "slate",
  },
];

export const adminCategories: AdminCategory[] = [
  { title: "Mens Wear", products: 64, trend: "+12% this week" },
  { title: "Womens Wear", products: 51, trend: "+8% this week" },
  { title: "Footwear", products: 28, trend: "Top repeat category" },
  { title: "Home", products: 24, trend: "Strong add-on sales" },
  { title: "Anime & Gifts", products: 18, trend: "High gift demand" },
  { title: "Beauty", products: 16, trend: "Best review scores" },
  { title: "Sujas Pickles", products: 0, trend: "Pickles and snacks launch" },
];

export const adminProducts: AdminProduct[] = [
  {
    name: "Urban Ease Overshirt",
    sku: "DS-MW-1004",
    category: "Mens Wear",
    price: "Rs 899",
    stock: 18,
    status: "Live",
  },
  {
    name: "Soft Step Slide",
    sku: "DS-FW-2081",
    category: "Footwear",
    price: "Rs 599",
    stock: 6,
    status: "Low stock",
  },
  {
    name: "Cloud Weave Bedsheet",
    sku: "DS-HM-3204",
    category: "Home",
    price: "Rs 1099",
    stock: 12,
    status: "Live",
  },
  {
    name: "Anime Desk Figure",
    sku: "DS-GF-4410",
    category: "Anime & Gifts",
    price: "Rs 1299",
    stock: 4,
    status: "Low stock",
  },
  {
    name: "Glow Ritual Kit",
    sku: "DS-BT-5522",
    category: "Beauty",
    price: "Rs 749",
    stock: 0,
    status: "Draft",
  },
];

export const adminOrders: AdminOrder[] = [
  {
    id: "#DS10281",
    customer: "Rahul S",
    items: "Overshirt, watch",
    total: "Rs 2,398",
    payment: "Razorpay",
    status: "Ready to ship",
  },
  {
    id: "#DS10279",
    customer: "Nandini K",
    items: "Bedsheet set",
    total: "Rs 1,099",
    payment: "UPI",
    status: "Packed",
  },
  {
    id: "#DS10274",
    customer: "Arjun M",
    items: "Slides, socks",
    total: "Rs 799",
    payment: "COD",
    status: "Pending",
  },
  {
    id: "#DS10271",
    customer: "Preethi R",
    items: "Anime Desk Figure",
    total: "Rs 1,299",
    payment: "Razorpay",
    status: "Return requested",
  },
];

export const adminCampaigns: AdminCampaign[] = [
  {
    title: "Weekend Fashion Push",
    subtitle: "Banner + category strip for menswear and womenswear conversions.",
    impact: "Potential lift: 18% CTR",
    accent: "blue",
  },
  {
    title: "Home Essentials Combo",
    subtitle: "Bedsheets, decor, and bulb essentials bundled for higher basket size.",
    impact: "Potential lift: Rs 240 AOV",
    accent: "green",
  },
  {
    title: "Gift Drop Coupon",
    subtitle: "Use GIFT15 to push anime figures, watches, and toys.",
    impact: "Potential lift: 9 extra orders/day",
    accent: "orange",
  },
];

export const adminReviews: AdminReview[] = [
  {
    customer: "Varsha P",
    product: "Glow Ritual Kit",
    rating: "4.8",
    note: "Loved the packaging and quick delivery. Wants bundle options.",
  },
  {
    customer: "Akhil T",
    product: "Soft Step Slide",
    rating: "4.4",
    note: "Comfort is strong. Asked for one more color and size 11.",
  },
  {
    customer: "Divya N",
    product: "Cloud Weave Bedsheet",
    rating: "4.6",
    note: "Great fabric feel. Wants a matching pillow cover upsell.",
  },
];

export const adminTasks: AdminTask[] = [
  {
    title: "Approve return request for order #DS10271",
    owner: "Support desk",
    due: "Today",
    priority: "High",
  },
  {
    title: "Upload fresh top banner for weekend drop",
    owner: "Marketing",
    due: "Today",
    priority: "Medium",
  },
  {
    title: "Restock Soft Step Slide sizes 8, 9, 10",
    owner: "Inventory",
    due: "Tomorrow",
    priority: "High",
  },
];
