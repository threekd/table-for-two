import type { Settings } from "./settings";
import type { SavedPhotos } from "./images/image";
export type Draft = {
  photos?: SavedPhotos;
  key: string;
  scope: string;
  dishId?: string;
  rev?: number;
  text: string;
  fields: Settings;
  time: number;
};
let opened: Promise<IDBDatabase> | undefined;
export function drafts() {
  if (!opened)
    opened = new Promise((resolve, reject) => {
      const req = indexedDB.open("table-for-two-drafts", 1);
      req.onupgradeneeded = () =>
        req.result
          .createObjectStore("drafts", { keyPath: "key" })
          .createIndex("scope", "scope");
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => reject(req.error);
    });
  return opened;
}
export async function listDrafts(scope: string): Promise<Draft[]> {
  const db = await drafts();
  return new Promise((resolve, reject) => {
    const r = db
      .transaction("drafts")
      .objectStore("drafts")
      .index("scope")
      .getAll(scope);
    r.onsuccess = () => resolve(r.result.sort((a, b) => b.time - a.time));
    r.onerror = () => reject(r.error);
  });
}
export async function persist(key: string, data?: Draft) {
  const db = await drafts();
  return new Promise<void>((resolve, reject) => {
    const tx = db.transaction("drafts", "readwrite");
    const store = tx.objectStore("drafts");
    if (data) store.put(data);
    else store.delete(key);
    tx.oncomplete = () => resolve();
    tx.onabort = () => reject(tx.error);
  });
}
export const activeKey = "tft-active-editor";
