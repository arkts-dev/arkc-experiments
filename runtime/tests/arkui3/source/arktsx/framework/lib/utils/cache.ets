/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

export class LruCache<T> {
  private values: Map<string, T> = new Map<string, T>();
  private maxEntries: int;
  /**
   * Called for every entry the cache drops — on overflow eviction and on
   * `clear()`. Without it an evicted value's native resources (a decoded image,
   * say) are only released whenever the GC happens to finalize the wrapper, so
   * callers that hold anything native must pass one.
   */
  private onEvict: ((key: string, value: T) => void) | undefined;

  constructor(maxEntries: int, onEvict?: (key: string, value: T) => void) {
    this.maxEntries = maxEntries;
    this.onEvict = onEvict;
  }

  public get(key: string): T | undefined {
    const hasKey = this.values.has(key);

    if (hasKey) {
      const entry = this.values.get(key)!;
      // Peek and re-insert to move to the end (most recent)
      this.values.delete(key);
      this.values.set(key, entry);
      return entry;
    }

    return undefined;
  }

  public set(key: string, value: T): void {
    if (this.values.has(key)) {
      // Delete existing so the new set puts it at the end
      this.values.delete(key);
    } else if (this.values.size >= this.maxEntries) {
      // Map.keys().next().value returns the oldest inserted key
      const firstKey = this.values.keys().next().value;
      if (firstKey !== undefined) {
        const evicted = this.values.get(firstKey);
        this.values.delete(firstKey);
        if (evicted !== undefined && this.onEvict !== undefined) {
          this.onEvict!(firstKey, evicted);
        }
      }
    }

    this.values.set(key, value);
  }

  /** Drop a single entry, notifying the eviction hook. Returns it, or undefined. */
  public delete(key: string): T | undefined {
    const existing = this.values.get(key);
    if (existing === undefined) return undefined;
    this.values.delete(key);
    if (this.onEvict !== undefined) {
      this.onEvict!(key, existing);
    }
    return existing;
  }

  /**
   * Visit keys in LRU order — oldest (most likely to be evicted next) first —
   * until `visit` returns false. For a caller trimming the cache this avoids
   * materializing every key, which is what a budget-driven sweep would otherwise
   * allocate on every single write.
   */
  public forEachKeyUntil(visit: (key: string) => boolean): void {
    for (const key of this.values.keys()) {
      if (!visit(key)) return;
    }
  }

  /**
   * Retune the entry bound. Overflow goes out through the same hook a normal
   * insert uses, so a value that is still in use is dropped from the cache and
   * left to the hook's rule — the one that decides between closing and holding
   * it for its user — rather than closed here.
   */
  public setMaxEntries(maxEntries: int): void {
    this.maxEntries = maxEntries;
    while (this.values.size > this.maxEntries) {
      const oldest = this.values.keys().next().value;
      if (oldest === undefined) return;
      const evicted = this.values.get(oldest);
      this.values.delete(oldest);
      if (evicted !== undefined && this.onEvict !== undefined) {
        this.onEvict!(oldest, evicted);
      }
    }
  }

  public has(key: string): boolean {
    return this.values.has(key);
  }

  get size(): int {
    return this.values.size;
  }

  public clear(): void {
    if (this.onEvict !== undefined) {
      for (const key of this.values.keys()) {
        const value = this.values.get(key);
        if (value !== undefined) {
          this.onEvict!(key, value);
        }
      }
    }
    this.values.clear();
  }
}
