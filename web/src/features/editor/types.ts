export type Step = {
  title: string | null;
  text: string;
  amounts: { name: string; amount: string }[];
};
export type Content = {
  ingredient_groups: {
    title: string;
    items: { raw: string; name: string; amount: string | null }[];
  }[];
  preparation: Step[];
  steps: Step[];
  tips: string[];
  sources: { title: string | null; url: string }[];
  extra_sections: { title: string | null; markdown: string }[];
};
export type Preview = {
  lines?: Record<string, number>;
  name: string | null;
  content: Content;
  issues: { message: string; severity: string; line: number | null }[];
  can_save: boolean;
};
export type Taxon = {
  id: string;
  name: string;
  rev: number;
  tone?: number | null;
  dish_count?: number;
};
export type Media = {
  id: string;
  width: number;
  height: number;
  byte_size: number;
  mime_type: string;
};
export type Options = { categories: Taxon[]; tags: Taxon[] };
export type Summary = {
  id: string;
  name: string;
  rev: number;
  tags: Taxon[];
  category: Taxon | null;
  cover: Media | null;
  cutout: Media | null;
  summary: string | null;
  flavor: string | null;
  main_ingredients: string[];
  is_listed: boolean;
  is_simple?: boolean;
  has_steps: boolean;
  ingredients: string[];
  created_at: string;
  updated_at: string;
};
export type Dish = Summary & {
  recipe: { markdown: string; content: Content | null } | null;
};
export type Page = { items: Summary[]; next_cursor: string | null };
