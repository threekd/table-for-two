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
  name: string | null;
  content: Content;
  issues: { message: string; severity: string; line: number | null }[];
  can_save: boolean;
};
export type Summary = {
  id: string;
  name: string;
  rev: number;
  summary: string | null;
  flavor: string | null;
  main_ingredients: string[];
  is_listed: boolean;
  has_steps: boolean;
  updated_at: string;
};
export type Dish = Summary & {
  recipe: { markdown: string; content: Content | null } | null;
};
export type Page = { items: Summary[]; next_cursor: string | null };
