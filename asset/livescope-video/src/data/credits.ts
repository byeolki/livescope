// The four Open Images V7 sample photos the app shows in sample mode, identified by matching the
// film strip of the v2 screenshots against ml/.cache/oi-causal; author and URL rows are from
// ml/runs/full.csv (Open Images metadata).

export type PhotoCredit = { subject: string; imageId: string; author: string; originalUrl: string };

export const SAMPLE_PHOTOS: readonly PhotoCredit[] = [
  { subject: "dog", imageId: "716c8c4a707a478a", author: "Fermented Thoughts", originalUrl: "https://c3.staticflickr.com/5/4138/4944034504_6f250ea768_o.jpg" },
  { subject: "car", imageId: "ea3ac8fd6e785008", author: "Autoviva", originalUrl: "https://c1.staticflickr.com/6/5216/5536947549_88f45cb6fd_o.jpg" },
  { subject: "forks", imageId: "d03b9c37cc6ceda1", author: "brett jordan", originalUrl: "https://farm2.staticflickr.com/2571/13014315783_3b05674a7f_o.jpg" },
  { subject: "snail", imageId: "ed9a50a23df2e446", author: "EO Waterbrunn", originalUrl: "https://farm7.staticflickr.com/2060/2355067853_9436901cb9_o.jpg" },
];

export const PHOTO_LICENCE = "CC BY 2.0";
export const PHOTO_CHANGES = "modified: cropped, resized, overlaid by LiveScope";
export const OPEN_IMAGES_NO_WARRANTY =
  "Google: “we make no representations or warranties regarding the license status of each image and you should verify the license for each image yourself.”";

export const MODEL_CREDITS: readonly { name: string; terms: string }[] = [
  { name: "DINOv2 ViT-S/14 with registers and its ImageNet linear head, Meta AI", terms: "Apache-2.0; converted to Core ML and split (modified)" },
  { name: "COCO 2017 images", terms: "SAE training activations only; no image redistributed" },
  { name: "Open Images V7", terms: "sample photos and example crops, CC BY 2.0 per image" },
  { name: "Qwen3-VL-8B-Instruct", terms: "Apache-2.0; offline feature labelling" },
  { name: "ImageNet class names (WordNet)", terms: "Deng et al. 2009; Princeton University" },
];
