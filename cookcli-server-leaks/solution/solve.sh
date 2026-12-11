#!/bin/bash
# Reference solution: the upstream cookcli fixes #639, #646, #655, #668, #666
# and #670, cherry-picked onto the task's base commit (4983af0) with the
# conflicts resolved for that base (parts touching code that only exists
# later upstream - pantry section rename, raw pantry editing, the pantry
# page's load error - were dropped; the pantry page's URL encoding was ported
# by hand). Tests are not part of the patch.
set -euo pipefail
cd "${COOKCLI_REPO:-/workspace}"
cat > /tmp/cookcli-oracle.patch <<'EOF_PATCH'
diff --git a/crates/core/src/shopping_list/store.rs b/crates/core/src/shopping_list/store.rs
index 418d552..15b14e3 100644
--- a/crates/core/src/shopping_list/store.rs
+++ b/crates/core/src/shopping_list/store.rs
@@ -304,6 +304,10 @@ impl ShoppingListStore {
     /// Remove the first entry whose path is `path`, and do nothing if there is
     /// none.
     ///
+    /// With the same recipe on the list twice — at another scale, or with other
+    /// sub-recipes — this cannot tell the two apart; use
+    /// [`remove_at`](Self::remove_at) to take a particular one.
+    ///
     /// Compaction of the checked log (which drops entries for ingredients
     /// no longer in any remaining recipe) is the caller's responsibility.
     /// The store has no parser context to expand recipe references into
@@ -321,6 +325,36 @@ impl ShoppingListStore {
         self.save_list(&list)
     }
 
+    /// Remove the entry at `index` in what [`load`](Self::load) returns, as
+    /// long as its path is still `path`.
+    ///
+    /// Answers `false` and changes nothing when it is not — the list changed
+    /// since the caller read it, so the entry it meant may be elsewhere or
+    /// gone, and taking another one with the same path would remove the wrong
+    /// one. The same compaction note as [`remove`](Self::remove) applies.
+    pub fn remove_at(&self, index: usize, path: &str) -> Result<bool, CoreError> {
+        self.migrate_if_needed()?;
+        let mut list = self.load_list()?;
+        // `load` lists recipe items only, so count those to find the item.
+        let pos = list
+            .items
+            .iter()
+            .enumerate()
+            .filter_map(|(pos, item)| match item {
+                ShoppingListItem::Recipe(r) => Some((pos, r)),
+                _ => None,
+            })
+            .nth(index)
+            .filter(|(_, r)| r.path == path)
+            .map(|(pos, _)| pos);
+        let Some(pos) = pos else {
+            return Ok(false);
+        };
+        list.items.remove(pos);
+        self.save_list(&list)?;
+        Ok(true)
+    }
+
     /// Empty the shopping list and forget everything that was ticked off.
     pub fn clear(&self) -> Result<(), CoreError> {
         self.save_list(&ShoppingList::default())?;
diff --git a/crates/core/src/shopping_list/store/tests.rs b/crates/core/src/shopping_list/store/tests.rs
index 392df9b..d178b30 100644
--- a/crates/core/src/shopping_list/store/tests.rs
+++ b/crates/core/src/shopping_list/store/tests.rs
@@ -196,6 +196,74 @@ fn removing_something_that_is_not_there_changes_nothing() {
     assert_eq!(paths, ["Soup.cook"]);
 }
 
+/// The same recipe twice, the first with its stock and the second without —
+/// what a page that adds a recipe, unticks a sub-recipe and adds it again
+/// stores.
+fn soup_twice(store: &ShoppingListStore) {
+    store
+        .add(StoredEntry {
+            included_references: Some(vec!["./Stock.cook".into()]),
+            ..entry("Soup.cook", 1.0)
+        })
+        .unwrap();
+    store
+        .add(StoredEntry {
+            included_references: Some(vec![]),
+            ..entry("Soup.cook", 2.0)
+        })
+        .unwrap();
+}
+
+#[test]
+fn remove_at_takes_that_entry_and_not_the_first_with_its_path() {
+    let dir = temp();
+    let store = store(&dir);
+    soup_twice(&store);
+
+    assert!(store.remove_at(1, "Soup.cook").expect("removes"));
+
+    let items = store.load().unwrap();
+    assert_eq!(items.len(), 1);
+    assert_eq!(items[0].scale, 1.0, "the first entry stays");
+    assert_eq!(
+        items[0].included_references.as_deref(),
+        Some(&["Stock.cook".to_string()][..]),
+        "with its sub-recipe"
+    );
+}
+
+#[test]
+fn remove_at_changes_nothing_when_the_entry_is_not_there_any_more() {
+    let dir = temp();
+    let store = store(&dir);
+    soup_twice(&store);
+    store.add(entry("Cake.cook", 1.0)).unwrap();
+    let before = list_file(&dir);
+
+    // Another path at that position: the list changed under the caller.
+    assert!(!store.remove_at(2, "Soup.cook").unwrap());
+    // Past the end.
+    assert!(!store.remove_at(3, "Soup.cook").unwrap());
+
+    assert_eq!(list_file(&dir), before);
+}
+
+#[test]
+fn remove_at_counts_the_entries_load_lists() {
+    let dir = temp();
+    let store = store(&dir);
+    // A free-hand ingredient, written by one of the apps, comes first in the
+    // file but is not one of the entries `load` returns.
+    write(
+        &base(&dir).join(".shopping-list"),
+        "salt\n./Soup.cook\n./Cake.cook\n",
+    );
+
+    assert!(store.remove_at(1, "Cake.cook").expect("removes"));
+
+    assert_eq!(list_file(&dir), "salt\n./Soup.cook\n");
+}
+
 #[test]
 fn clear_empties_the_list_and_the_checked_log() {
     let dir = temp();
diff --git a/docs/api.md b/docs/api.md
index d0aab22..646af09 100644
--- a/docs/api.md
+++ b/docs/api.md
@@ -48,7 +48,7 @@ Browse, read, write and delete `.cook` files under the server's recipe directory
 
 List every recipe as a directory tree
 
-Returns the recipe tree rooted at the server's base path. Every node — root, directory, and file alike — carries the same four keys: `children`, `name`, `path`, `recipe`. `recipe` is `null` for a directory and non-null for a file; that is the discriminator, not the key's presence. Menus (`.menu`) appear in the same tree as recipes. A recipe's `metadata` keeps the types its frontmatter used, except `tags`, which is always an array of strings: the comma-separated spelling `tags: breakfast, quick` is split into the same array the list spelling `tags: [breakfast, quick]` gives.
+Returns the recipe tree rooted at the server's base path. Every node — root, directory, and file alike — carries the same four keys: `children`, `name`, `path`, `recipe`. `recipe` is `null` for a directory and non-null for a file; that is the discriminator, not the key's presence. Every `path`, and a recipe's `source.path`, is relative to the recipe directory, the root's being `""`; it is what `GET /api/recipes/{*path}` takes. Where the directory is on the server is never sent. Menus (`.menu`) appear in the same tree as recipes. A recipe's `metadata` keeps the types its frontmatter used, except `tags`, which is always an array of strings: the comma-separated spelling `tags: breakfast, quick` is split into the same array the list spelling `tags: [breakfast, quick]` gives.
 
 Response:
 
@@ -60,7 +60,7 @@ Response:
         "Easy Pancakes": {
           "children": {},
           "name": "Easy Pancakes",
-          "path": "/absolute/path/to/seed/Breakfast/Easy Pancakes.cook",
+          "path": "Breakfast/Easy Pancakes.cook",
           "recipe": {
             "metadata": {
               "author": "CookCLI Team",
@@ -69,19 +69,19 @@ Response:
               "description": "Simple crepes that are perfect for a lazy weekend breakfast."
             },
             "source": {
-              "path": "/absolute/path/to/seed/Breakfast/Easy Pancakes.cook",
+              "path": "Breakfast/Easy Pancakes.cook",
               "source_type": "Path"
             }
           }
         }
       },
       "name": "Breakfast",
-      "path": "/absolute/path/to/seed/Breakfast",
+      "path": "Breakfast",
       "recipe": null
     }
   },
   "name": "seed",
-  "path": "/absolute/path/to/seed",
+  "path": "",
   "recipe": null
 }
 ```
@@ -357,7 +357,7 @@ Response:
 
 Fetch a recipe asset
 
-Serves files straight from the recipe directory — this is where recipe images live. The `image` field returned by `GET /api/recipes/{*path}` is already a URL into this route. Responses carry `Cache-Control: no-cache`, so a browser checks back each time — a cheap `304` through the `ETag` when nothing changed — and a picture replaced under the same name shows up at once.
+Serves the recipes' pictures from the recipe directory. The `image` field returned by `GET /api/recipes/{*path}` is already a URL into this route. Only `jpg`, `jpeg`, `png`, `webp`, `gif` and `avif` files are served, and nothing in a folder or under a name starting with `.`; anything else is a `404`. Responses carry `Cache-Control: no-cache`, so a browser checks back each time — a cheap `304` through the `ETag` when nothing changed — and a picture replaced under the same name shows up at once.
 
 | Name | In | Type | Required | Description |
 |------|----|------|----------|-------------|
@@ -791,16 +791,17 @@ Request body:
 
 Remove one recipe from the stored list
 
-Also compacts the checked log, dropping checks for ingredients no longer referenced by any remaining recipe — best-effort; a compaction failure does not fail the remove itself. Responds `200 OK` with an empty body.
+Also compacts the checked log, dropping checks for ingredients no longer referenced by any remaining recipe — best-effort; a compaction failure does not fail the remove itself. Responds `200 OK` with an empty body, or `409 Conflict` when the entry at `index` is no longer `path` — the list changed since it was read, and nothing was removed.
 
 | Name | In | Type | Required | Description |
 |------|----|------|----------|-------------|
 | `path` | body | `string` | yes | Recipe path exactly as stored. |
+| `index` | body | `integer` | no | Position of the entry in `GET /api/shopping_list/items`, counting from 0. The same recipe can be on the list more than once; without `index` the first entry with `path` is removed. |
 
 Request body:
 
 ```json
-{ "path": "Salads/Caprese.cook" }
+{ "path": "Salads/Caprese.cook", "index": 1 }
 ```
 
 ### `POST /api/shopping_list/clear`
@@ -899,8 +900,8 @@ Creates the section if it does not exist. The response claims success and report
 
 | Name | In | Type | Required | Description |
 |------|----|------|----------|-------------|
-| `section` | body | `string` | yes | Section to add the item to. |
-| `name` | body | `string` | yes | Item name. |
+| `section` | body | `string` | yes | Section to add the item to. `400` when it is `.` or `..`, or contains a slash, a backslash, `#`, `?` or a control character: it becomes a segment of the `/api/pantry/{section}/{name}` URL. |
+| `name` | body | `string` | yes | Item name. `400` when it is `.` or `..`, or contains a control character. |
 | `quantity` | body | `string` | no | Amount as `VALUE%UNIT`, or any other string such as `unlim`. |
 | `bought` | body | `string` | no | Purchase date. Accepts `YYYY-MM-DD`, `DD.MM.YYYY`, `DD/MM/YYYY`, `MM/DD/YYYY`, `YYYY.MM.DD` or `DD-MM-YYYY`. |
 | `expire` | body | `string` | no | Expiry date, same accepted formats as `bought`. |
@@ -1021,14 +1022,15 @@ Reads and changes `aisle.conf`, which groups the shopping list by store aisle: a
 
 Read the aisles
 
-Aisles in file order, which is the order the shopping list uses. Each ingredient's first name is the one the shopping list shows; the others are merged into it. `warnings` lists the lines the parser skipped, such as a name listed twice. Without an aisle file, `configured` is `false`, `path` and `revision` are `null` and `aisles` is empty. The response below is trimmed to two of the seed's eight aisles and a few ingredients each.
+Aisles in file order, which is the order the shopping list uses. Each ingredient's first name is the one the shopping list shows; the others are merged into it. `warnings` lists the lines the parser skipped, such as a name listed twice. `file` is where the aisle file is, relative to the recipe directory; for the global one, outside it, `file` is `null` and `shared` is `true`, since other recipe directories use it too. The full path is never sent. Without an aisle file, `configured` and `shared` are `false`, `file` and `revision` are `null` and `aisles` is empty. The response below is trimmed to two of the seed's eight aisles and a few ingredients each.
 
 Response:
 
 ```json
 {
   "configured": true,
-  "path": "/path/to/recipes/config/aisle.conf",
+  "file": "config/aisle.conf",
+  "shared": false,
   "revision": "edbf1fd2579f964e",
   "aisles": [
     {
@@ -1054,7 +1056,7 @@ Response:
 
 Create an aisle file
 
-Creates an empty `config/aisle.conf` in the recipe directory and answers `201` with the same shape as `GET /api/aisles`. `409` if an aisle file already exists, wherever it was found.
+Creates an empty `config/aisle.conf` in the recipe directory and answers `201` with the same shape as `GET /api/aisles`. `409` if an aisle file already exists, wherever it was found (the answer does not say where).
 
 ### `POST /api/aisles/changes`
 
@@ -1106,7 +1108,6 @@ Response:
 
 ```json
 {
-  "path": "/path/to/recipes/config/aisle.conf",
   "content": "[fruit and veg]\napples\nbananas\ngrapes\n",
   "revision": "edbf1fd2579f964e"
 }
diff --git a/locales/de-DE/aisles.ftl b/locales/de-DE/aisles.ftl
index 9da9d2c..4a8f777 100644
--- a/locales/de-DE/aisles.ftl
+++ b/locales/de-DE/aisles.ftl
@@ -61,3 +61,4 @@ aisles-add-to-aisle = Zum Gang hinzufügen
 aisles-add-as-names = Oder als weitere Namen hinzufügen von
 aisles-choose-ingredient = Zutat…
 aisles-move-to-aisle = In Gang verschieben
+aisles-shared-file = Dies ist die globale Gang-Datei, die auch deine anderen Rezeptordner verwenden.
diff --git a/locales/en-US/aisles.ftl b/locales/en-US/aisles.ftl
index 3ff88e4..1b60fe9 100644
--- a/locales/en-US/aisles.ftl
+++ b/locales/en-US/aisles.ftl
@@ -61,3 +61,4 @@ aisles-add-to-aisle = Add to aisle
 aisles-add-as-names = Or add as other names of
 aisles-choose-ingredient = Ingredient…
 aisles-move-to-aisle = Move to aisle
+aisles-shared-file = This is the global aisle file, shared with your other recipe folders.
diff --git a/locales/es-ES/aisles.ftl b/locales/es-ES/aisles.ftl
index e6f8870..6302fd7 100644
--- a/locales/es-ES/aisles.ftl
+++ b/locales/es-ES/aisles.ftl
@@ -61,3 +61,4 @@ aisles-add-to-aisle = Añadir al pasillo
 aisles-add-as-names = O añadir como otros nombres de
 aisles-choose-ingredient = Ingrediente…
 aisles-move-to-aisle = Mover al pasillo
+aisles-shared-file = Es el archivo de pasillos global, compartido con tus otras carpetas de recetas.
diff --git a/locales/eu-ES/aisles.ftl b/locales/eu-ES/aisles.ftl
index a3a5efd..63fa0b5 100644
--- a/locales/eu-ES/aisles.ftl
+++ b/locales/eu-ES/aisles.ftl
@@ -61,3 +61,4 @@ aisles-add-to-aisle = Gehitu korridorera
 aisles-add-as-names = Edo gehitu honen beste izen gisa:
 aisles-choose-ingredient = Osagaia…
 aisles-move-to-aisle = Mugitu korridorera
+aisles-shared-file = Korridore-fitxategi orokorra da, zure beste errezeta-karpetekin partekatua.
diff --git a/locales/fr-FR/aisles.ftl b/locales/fr-FR/aisles.ftl
index 3291338..6807fce 100644
--- a/locales/fr-FR/aisles.ftl
+++ b/locales/fr-FR/aisles.ftl
@@ -61,3 +61,4 @@ aisles-add-to-aisle = Ajouter au rayon
 aisles-add-as-names = Ou ajouter comme autres noms de
 aisles-choose-ingredient = Ingrédient…
 aisles-move-to-aisle = Déplacer vers le rayon
+aisles-shared-file = C'est le fichier de rayons global, partagé avec vos autres dossiers de recettes.
diff --git a/locales/it-IT/aisles.ftl b/locales/it-IT/aisles.ftl
index 3e24e65..02b16a2 100644
--- a/locales/it-IT/aisles.ftl
+++ b/locales/it-IT/aisles.ftl
@@ -61,3 +61,4 @@ aisles-add-to-aisle = Aggiungi alla corsia
 aisles-add-as-names = Oppure aggiungi come altri nomi di
 aisles-choose-ingredient = Ingrediente…
 aisles-move-to-aisle = Sposta nella corsia
+aisles-shared-file = È il file delle corsie globale, condiviso con le altre cartelle di ricette.
diff --git a/locales/ja-JP/aisles.ftl b/locales/ja-JP/aisles.ftl
index f9d9097..2c877b8 100644
--- a/locales/ja-JP/aisles.ftl
+++ b/locales/ja-JP/aisles.ftl
@@ -61,3 +61,4 @@ aisles-add-to-aisle = 売り場に追加
 aisles-add-as-names = または次の材料の別名として追加:
 aisles-choose-ingredient = 材料…
 aisles-move-to-aisle = 売り場を移動
+aisles-shared-file = これは共通の売り場ファイルで、ほかのレシピフォルダーでも使われます。
diff --git a/locales/nl-NL/aisles.ftl b/locales/nl-NL/aisles.ftl
index 8f39baf..5bbf510 100644
--- a/locales/nl-NL/aisles.ftl
+++ b/locales/nl-NL/aisles.ftl
@@ -61,3 +61,4 @@ aisles-add-to-aisle = Toevoegen aan gangpad
 aisles-add-as-names = Of toevoegen als andere namen van
 aisles-choose-ingredient = Ingrediënt…
 aisles-move-to-aisle = Verplaatsen naar gangpad
+aisles-shared-file = Dit is het algemene gangpadenbestand, gedeeld met je andere receptenmappen.
diff --git a/locales/sv-SE/aisles.ftl b/locales/sv-SE/aisles.ftl
index 09906fa..bb30e1e 100644
--- a/locales/sv-SE/aisles.ftl
+++ b/locales/sv-SE/aisles.ftl
@@ -61,3 +61,4 @@ aisles-add-to-aisle = Lägg till i gång
 aisles-add-as-names = Eller lägg till som andra namn på
 aisles-choose-ingredient = Ingrediens…
 aisles-move-to-aisle = Flytta till gång
+aisles-shared-file = Det här är den globala gångfilen, som delas med dina andra receptmappar.
diff --git a/src/server/auth/middleware.rs b/src/server/auth/middleware.rs
index b833155..2cff988 100644
--- a/src/server/auth/middleware.rs
+++ b/src/server/auth/middleware.rs
@@ -61,15 +61,12 @@ const RECIPE_READS: &[&str] = &[
     "/atom.xml",
     "/rss.xml",
     "/static",
+    // Pictures only, whoever asks: see `server::static_files`.
+    "/api/static",
     "/api/recipes",
     "/api/search",
 ];
 
-/// The files a guest may fetch from the recipe directory under
-/// `--recipes-only`: the recipes' pictures. Not the shopping list, the
-/// pantry or anything else that happens to live there.
-const PICTURES: &[&str] = &["jpg", "jpeg", "png", "webp", "gif", "avif"];
-
 /// Whether `path` is `prefix` or lies below it: `/edit` covers `/edit/Soup`
 /// but not `/editor-notes`.
 fn under(path: &str, prefix: &str) -> bool {
@@ -118,14 +115,6 @@ pub fn browses_recipes(method: &Method, path: &str) -> bool {
     if path == "/" {
         return true;
     }
-    if under(path, "/api/static") {
-        return path.rsplit_once('.').is_some_and(|(name, extension)| {
-            !name.ends_with('/')
-                && PICTURES
-                    .iter()
-                    .any(|picture| extension.eq_ignore_ascii_case(picture))
-        });
-    }
     RECIPE_READS.iter().any(|prefix| under(path, prefix))
 }
 
@@ -413,13 +402,6 @@ mod tests {
             "/api/ws/lsp",
             "/api/sync/status",
             "/api/recipe_image/Soup.cook",
-            "/api/static/.shopping-list",
-            "/api/static/.shopping-checked",
-            "/api/static/config/pantry.conf",
-            "/api/static/Week.menu",
-            "/api/static/Soup.cook",
-            "/api/static/.jpg",
-            "/api/static/Mains/.png",
             "/api/anything-added-later",
             // Look-alikes of allowed paths.
             "/recipes",
diff --git a/src/server/handlers/aisles.rs b/src/server/handlers/aisles.rs
index ab2c909..7641784 100644
--- a/src/server/handlers/aisles.rs
+++ b/src/server/handlers/aisles.rs
@@ -11,7 +11,7 @@ use axum::{
     extract::{Extension, Json, State},
     http::StatusCode,
 };
-use camino::Utf8PathBuf;
+use camino::{Utf8Path, Utf8PathBuf};
 use serde::{Deserialize, Serialize};
 use std::sync::Arc;
 
@@ -25,7 +25,13 @@ pub struct Aisles {
     /// Whether there is an aisle file at all. Without one, everything lands
     /// in the shopping list's "other" group.
     pub configured: bool,
-    pub path: Option<String>,
+    /// Where the file is, relative to the recipe directory, when it is inside
+    /// it. Never the full path: these answers go to anyone who may read, and
+    /// the server's directories and account name are none of their business.
+    pub file: Option<String>,
+    /// Whether it is the global aisle file, outside the recipe directory,
+    /// which other recipe directories use too.
+    pub shared: bool,
     /// Hands back with a change; see the module note.
     pub revision: Option<String>,
     pub aisles: Vec<Aisle>,
@@ -51,14 +57,19 @@ impl Aisles {
     fn unconfigured() -> Self {
         Self {
             configured: false,
-            path: None,
+            file: None,
+            shared: false,
             revision: None,
             aisles: Vec::new(),
             warnings: Vec::new(),
         }
     }
 
-    fn from_text(path: &Utf8PathBuf, text: &str) -> Self {
+    fn from_text(base: &Utf8Path, path: &Utf8Path, text: &str) -> Self {
+        let file = path
+            .strip_prefix(base)
+            .ok()
+            .map(|file| file.as_str().replace('\\', "/"));
         let parsed = cooklang::aisle::parse_lenient(text);
         let aisles = parsed
             .output()
@@ -86,7 +97,8 @@ impl Aisles {
             .unwrap_or_default();
         Self {
             configured: true,
-            path: Some(path.to_string()),
+            shared: file.is_none(),
+            file,
             revision: Some(revision(text)),
             aisles,
             warnings: parsed
@@ -176,7 +188,7 @@ fn parse_problem(text: &str) -> Option<String> {
 /// The aisles, for the API and for the aisles page alike.
 pub async fn load(state: &AppState) -> Result<Aisles, ApiError> {
     Ok(match read(state).await? {
-        Some((path, text)) => Aisles::from_text(&path, &text),
+        Some((path, text)) => Aisles::from_text(&state.base_path, &path, &text),
         None => Aisles::unconfigured(),
     })
 }
@@ -194,9 +206,11 @@ pub async fn create_aisles(
 ) -> Result<(StatusCode, Json<Aisles>), ApiError> {
     let _guard = state.aisle_lock.lock().await;
     if let Some(path) = state.aisle_file() {
+        // Where it is goes to the server's log only, not to the client.
+        tracing::info!("Not creating an aisle file: there is one at {path}");
         return Err((
             StatusCode::CONFLICT,
-            json_error(format!("There is already an aisle file at {path}")),
+            json_error("There is already an aisle file"),
         ));
     }
 
@@ -232,7 +246,10 @@ pub async fn create_aisles(
             activity::file(&state.base_path, &path)
         ),
     );
-    Ok((StatusCode::CREATED, Json(Aisles::from_text(&path, ""))))
+    Ok((
+        StatusCode::CREATED,
+        Json(Aisles::from_text(&state.base_path, &path, "")),
+    ))
 }
 
 /// One change to the aisles. `name` is an aisle's name, or any one of an
@@ -458,12 +475,11 @@ pub async fn change_aisles(
     for change in &request.changes {
         change.record(&viewer);
     }
-    Ok(Json(Aisles::from_text(&path, &changed)))
+    Ok(Json(Aisles::from_text(&state.base_path, &path, &changed)))
 }
 
 #[derive(Debug, Serialize)]
 pub struct RawAisles {
-    pub path: String,
     pub content: String,
     pub revision: String,
 }
@@ -472,9 +488,8 @@ pub struct RawAisles {
 pub async fn get_raw_aisles(
     State(state): State<Arc<AppState>>,
 ) -> Result<Json<RawAisles>, ApiError> {
-    let (path, text) = read_existing(&state).await?;
+    let (_, text) = read_existing(&state).await?;
     Ok(Json(RawAisles {
-        path: path.to_string(),
         revision: revision(&text),
         content: text,
     }))
@@ -509,7 +524,11 @@ pub async fn put_raw_aisles(
             activity::file(&state.base_path, &path)
         ),
     );
-    Ok(Json(Aisles::from_text(&path, &update.content)))
+    Ok(Json(Aisles::from_text(
+        &state.base_path,
+        &path,
+        &update.content,
+    )))
 }
 
 #[derive(Debug, Serialize)]
diff --git a/src/server/handlers/common.rs b/src/server/handlers/common.rs
index 16706d8..4934197 100644
--- a/src/server/handlers/common.rs
+++ b/src/server/handlers/common.rs
@@ -3,8 +3,11 @@ use camino::{Utf8Path, Utf8PathBuf};
 
 pub type ApiError = (StatusCode, Json<serde_json::Value>);
 
+/// The JSON body of an error response. The message goes through
+/// [`private_paths::hide`](crate::server::private_paths::hide), so a path in it
+/// does not say where the server keeps its files.
 pub fn json_error(msg: impl std::fmt::Display) -> Json<serde_json::Value> {
-    Json(serde_json::json!({ "error": msg.to_string() }))
+    Json(serde_json::json!({ "error": crate::server::private_paths::hide(&msg.to_string()) }))
 }
 
 /// Whether `path`, taken from a request, may be joined to the recipe
@@ -42,6 +45,20 @@ pub fn check_path(p: &str) -> Result<(), ApiError> {
 /// page in front of them, will touch.
 const RECIPE_FILE_EXTENSIONS: [&str; 2] = ["cook", "menu"];
 
+/// Whether `path` from a request may name a recipe or menu to read: it is a
+/// [`is_request_path`], and its extension, if any, is `.cook` or `.menu`.
+///
+/// `cooklang-find` resolves a name without an extension to its `.cook` or
+/// `.menu` file, but opens a name with any other extension as it is, so
+/// without the second rule `/recipe/config/pantry.conf` showed the pantry
+/// configuration as recipe steps, to `--recipes-only` guests too (#658).
+pub fn is_recipe_request(path: &str) -> bool {
+    is_request_path(path)
+        && Utf8Path::new(path)
+            .extension()
+            .is_none_or(|ext| RECIPE_FILE_EXTENSIONS.contains(&ext))
+}
+
 /// Where a request path lands among the recipe and menu files.
 #[derive(Debug, PartialEq, Eq)]
 pub enum RecipeFile {
diff --git a/src/server/handlers/pantry.rs b/src/server/handlers/pantry.rs
index f915647..0aa4f5d 100644
--- a/src/server/handlers/pantry.rs
+++ b/src/server/handlers/pantry.rs
@@ -69,7 +69,8 @@ impl AddPantryItem {
     ///
     /// # Errors
     ///
-    /// When the section or the name is blank.
+    /// When the section or the name is blank, or cannot be a segment of the
+    /// `/api/pantry/{section}/{name}` URL the pantry page edits it through.
     fn trimmed(self) -> Result<Self, &'static str> {
         let section = self.section.trim().to_string();
         let name = self.name.trim().to_string();
@@ -79,6 +80,13 @@ impl AddPantryItem {
         if name.is_empty() {
             return Err("Item name cannot be empty");
         }
+        if !is_section_segment(&section) {
+            return Err(SECTION_SEGMENT_ERROR);
+        }
+        // The page encodes names; only the dot steps survive that.
+        if !is_url_segment(&name) {
+            return Err("Item name cannot be . or .. or contain control characters");
+        }
 
         let attribute = |value: Option<String>| {
             value
@@ -96,6 +104,24 @@ impl AddPantryItem {
     }
 }
 
+/// Whether `value`, once percent-encoded, stays one path segment: browsers
+/// resolve `.` and `..` (encoded or not) as steps up the path, and drop tabs
+/// and newlines from URLs.
+fn is_url_segment(value: &str) -> bool {
+    value != "." && value != ".." && !value.chars().any(char::is_control)
+}
+
+/// Whether `section` can name a section the pantry page edits items of. A
+/// section is a TOML table name, so nothing needs these characters. Kept,
+/// `../recipes/Soup.cook#` would send whoever edits an item of it to
+/// `/api/recipes/Soup.cook` with their own rights.
+fn is_section_segment(section: &str) -> bool {
+    is_url_segment(section) && !section.contains(['/', '\\', '#', '?'])
+}
+
+const SECTION_SEGMENT_ERROR: &str =
+    "Section cannot be . or .. or contain /, \\, #, ? or control characters";
+
 #[derive(Debug, Deserialize)]
 pub struct UpdatePantryItem {
     pub quantity: Option<String>,
@@ -438,7 +464,7 @@ fn serialize_pantry_to_regular_toml(pantry_conf: &cooklang::pantry::PantryConf)
 
 #[cfg(test)]
 mod tests {
-    use super::AddPantryItem;
+    use super::{is_section_segment, AddPantryItem};
 
     fn item(section: &str, name: &str, quantity: Option<&str>) -> AddPantryItem {
         AddPantryItem {
@@ -469,4 +495,50 @@ mod tests {
         assert!(item("fridge", "   ", None).trimmed().is_err());
         assert!(item(" ", "Milk", None).trimmed().is_err());
     }
+
+    #[test]
+    fn a_section_that_would_leave_the_pantry_url_is_refused() {
+        for section in [
+            "../recipes/Soup.cook#",
+            "..",
+            " . ",
+            "a/b",
+            "a\\b",
+            "a#b",
+            "a?b",
+            "fr\nidge",
+        ] {
+            assert!(
+                item(section, "Milk", None).trimmed().is_err(),
+                "{section:?} was accepted"
+            );
+        }
+        assert!(item("Dry goods & spices", "Milk", None).trimmed().is_ok());
+    }
+
+    #[test]
+    fn a_section_check_covers_renames_too() {
+        // `rename_section` checks the trimmed new name with this.
+        for section in ["../recipes/Soup.cook#", "..", ".", "a/b", "a#b", "fr\nidge"] {
+            assert!(!is_section_segment(section), "{section:?} was accepted");
+        }
+        assert!(is_section_segment("Dry goods & spices"));
+    }
+
+    #[test]
+    fn an_item_name_that_would_leave_the_pantry_url_is_refused() {
+        for name in ["..", ".", "Mi\tlk"] {
+            assert!(
+                item("fridge", name, None).trimmed().is_err(),
+                "{name:?} was accepted"
+            );
+        }
+        // The page encodes names, so these stay in their segment.
+        for name in ["salt/pepper", "Milk #2", "...", "50% cream"] {
+            assert!(
+                item("fridge", name, None).trimmed().is_ok(),
+                "{name:?} was refused"
+            );
+        }
+    }
 }
diff --git a/src/server/handlers/recipes.rs b/src/server/handlers/recipes.rs
index 36d7bab..89ff6f3 100644
--- a/src/server/handlers/recipes.rs
+++ b/src/server/handlers/recipes.rs
@@ -3,7 +3,9 @@ use crate::web::viewer::Viewer;
 use crate::{
     server::{
         handlers::{
-            common::{check_path, normalize_tags, recipe_file, RecipeFile},
+            common::{
+                check_path, is_recipe_request, json_error, normalize_tags, recipe_file, RecipeFile,
+            },
             recipe_rename::RECIPE_FILES,
         },
         AppState,
@@ -15,7 +17,7 @@ use axum::{
     http::StatusCode,
     Json,
 };
-use camino::Utf8PathBuf;
+use camino::{Utf8Path, Utf8PathBuf};
 use cooklang_find;
 use serde::{Deserialize, Serialize};
 use serde_json;
@@ -32,10 +34,6 @@ pub struct SearchQuery {
     q: String,
 }
 
-fn json_error(msg: impl std::fmt::Display) -> Json<serde_json::Value> {
-    Json(serde_json::json!({ "error": msg.to_string() }))
-}
-
 pub async fn all_recipes(
     State(state): State<Arc<AppState>>,
 ) -> Result<Json<serde_json::Value>, (StatusCode, Json<serde_json::Value>)> {
@@ -49,10 +47,44 @@ pub async fn all_recipes(
         (StatusCode::INTERNAL_SERVER_ERROR, json_error(&e))
     })?;
     normalize_tree_tags(&mut recipes);
+    relative_tree_paths(&mut recipes, &state.base_path);
 
     Ok(Json(recipes))
 }
 
+/// Rewrites each node's `path`, and its recipe's `source.path`, relative to
+/// the recipe directory; the root's becomes `""`.
+///
+/// `cooklang_find` hands them over absolute. This answer goes to anyone who
+/// may read, signed in or not, and where the collection sits on the server,
+/// under which account, is none of their business; a client only needs the
+/// path within the collection.
+fn relative_tree_paths(node: &mut serde_json::Value, base: &Utf8Path) {
+    for pointer in ["/path", "/recipe/source/path"] {
+        if let Some(path) = node.pointer_mut(pointer) {
+            if let Some(text) = path.as_str() {
+                *path = relative_path(text, base).into();
+            }
+        }
+    }
+    if let Some(children) = node.get_mut("children").and_then(|c| c.as_object_mut()) {
+        for child in children.values_mut() {
+            relative_tree_paths(child, base);
+        }
+    }
+}
+
+/// `path` relative to `base`, with `/` between components on every platform.
+/// A path outside `base`, which `cooklang_find` does not produce, comes back
+/// as its file name alone rather than as where it is.
+fn relative_path(path: &str, base: &Utf8Path) -> String {
+    let path = Utf8Path::new(path);
+    match path.strip_prefix(base) {
+        Ok(inside) => inside.as_str().replace('\\', "/"),
+        Err(_) => path.file_name().unwrap_or_default().to_string(),
+    }
+}
+
 /// Normalises `tags` on every recipe node of a serialised recipe tree.
 ///
 /// Directory nodes carry a null `recipe` and only recurse.
@@ -73,6 +105,13 @@ pub async fn recipe(
     Query(query): Query<RecipeQuery>,
 ) -> Result<Json<serde_json::Value>, (StatusCode, Json<serde_json::Value>)> {
     check_path(&path)?;
+    if !is_recipe_request(&path) {
+        tracing::error!("Recipe not found: {path}");
+        return Err((
+            StatusCode::NOT_FOUND,
+            json_error(format!("Recipe not found: {path}")),
+        ));
+    }
 
     let entry = cooklang_find::get_recipe(vec![&state.base_path], &Utf8PathBuf::from(&path))
         .map_err(|e| {
@@ -303,3 +342,64 @@ pub async fn recipe_delete(
         "path": path
     })))
 }
+
+#[cfg(test)]
+mod tests {
+    use super::*;
+    use serde_json::json;
+
+    #[test]
+    fn tree_paths_become_relative_to_the_collection() {
+        let base = Utf8Path::new("/srv/cook/recipes");
+        let mut tree = json!({
+            "name": "recipes",
+            "path": "/srv/cook/recipes",
+            "recipe": null,
+            "children": {
+                "Breakfast": {
+                    "name": "Breakfast",
+                    "path": "/srv/cook/recipes/Breakfast",
+                    "recipe": null,
+                    "children": {
+                        "Pancakes": {
+                            "name": "Pancakes",
+                            "path": "/srv/cook/recipes/Breakfast/Pancakes.cook",
+                            "recipe": {
+                                "metadata": {},
+                                "source": {
+                                    "path": "/srv/cook/recipes/Breakfast/Pancakes.cook",
+                                    "source_type": "Path"
+                                }
+                            },
+                            "children": {}
+                        }
+                    }
+                }
+            }
+        });
+
+        relative_tree_paths(&mut tree, base);
+
+        assert_eq!(tree["path"], "");
+        let breakfast = &tree["children"]["Breakfast"];
+        assert_eq!(breakfast["path"], "Breakfast");
+        let pancakes = &breakfast["children"]["Pancakes"];
+        assert_eq!(pancakes["path"], "Breakfast/Pancakes.cook");
+        assert_eq!(
+            pancakes["recipe"]["source"]["path"],
+            "Breakfast/Pancakes.cook"
+        );
+        assert_eq!(pancakes["recipe"]["source"]["source_type"], "Path");
+        assert!(!tree.to_string().contains("/srv/cook"), "{tree}");
+    }
+
+    #[test]
+    fn a_path_outside_the_collection_keeps_only_its_name() {
+        let base = Utf8Path::new("/srv/cook/recipes");
+        assert_eq!(relative_path("/home/someone/Soup.cook", base), "Soup.cook");
+        assert_eq!(
+            relative_path("/srv/cook/recipes-old/Soup.cook", base),
+            "Soup.cook"
+        );
+    }
+}
diff --git a/src/server/handlers/shopping_list.rs b/src/server/handlers/shopping_list.rs
index e11fa68..9f1f71b 100644
--- a/src/server/handlers/shopping_list.rs
+++ b/src/server/handlers/shopping_list.rs
@@ -1,4 +1,4 @@
-use crate::server::handlers::common::check_path;
+use crate::server::handlers::common::{check_path, json_error};
 use crate::server::{activity, AppState};
 use crate::util::recipe_info::{resolve_recipe_info, RecipeInfo};
 use crate::util::PARSER;
@@ -60,10 +60,7 @@ pub async fn shopping_list(
         )
         .map_err(|e| {
             tracing::error!("Error processing recipe: {}", e);
-            (
-                StatusCode::BAD_REQUEST,
-                Json(serde_json::json!({ "error": e.to_string() })),
-            )
+            (StatusCode::BAD_REQUEST, json_error(e))
         })?;
 
         for diagnostic in diagnostics {
@@ -73,24 +70,8 @@ pub async fn shopping_list(
 
     let mut list = merged(ingredients);
 
-    // Load aisle configuration with lenient parsing
-    let aisle_content = if let Some(path) = &state.aisle_file() {
-        match std::fs::read_to_string(path) {
-            Ok(content) => {
-                tracing::debug!("Loaded aisle file from: {:?}", path);
-                content
-            }
-            Err(e) => {
-                tracing::warn!("Failed to read aisle file from {:?}: {}", path, e);
-                String::new()
-            }
-        }
-    } else {
-        tracing::debug!("No aisle file configured");
-        String::new()
-    };
-
     // Parse aisle with lenient parsing
+    let aisle_content = read_aisle_file(&state);
     let aisle_result = cooklang::aisle::parse_lenient(&aisle_content);
 
     if aisle_result.report().has_warnings() {
@@ -216,10 +197,7 @@ pub async fn get_shopping_list_items(
     let store = ShoppingListStore::new(&state.base_path);
     let mut items = store.load().map_err(|e| {
         tracing::error!("Failed to load shopping list: {:?}", e);
-        (
-            StatusCode::INTERNAL_SERVER_ERROR,
-            Json(serde_json::json!({ "error": e.to_string() })),
-        )
+        (StatusCode::INTERNAL_SERVER_ERROR, json_error(e))
     })?;
     let core_ctx = cookcli_core::Context::new(state.base_path.clone());
     name_by_title(&core_ctx, &mut items);
@@ -321,10 +299,7 @@ pub async fn add_to_shopping_list(
 
     store.add(item).map_err(|e| {
         tracing::error!("Failed to add to shopping list: {:?}", e);
-        (
-            StatusCode::INTERNAL_SERVER_ERROR,
-            Json(serde_json::json!({ "error": e.to_string() })),
-        )
+        (StatusCode::INTERNAL_SERVER_ERROR, json_error(e))
     })?;
     activity::record(&viewer, added);
 
@@ -343,6 +318,12 @@ fn scaled(scale: f64) -> String {
 #[derive(Debug, Deserialize)]
 pub struct RemoveItemRequest {
     pub path: String,
+    /// The entry's position in `GET /api/shopping_list/items`. The same
+    /// recipe can be on the list twice, at another scale or with other
+    /// sub-recipes, and the path alone cannot say which one to take. `None`
+    /// takes the first entry with `path`.
+    #[serde(default)]
+    pub index: Option<usize>,
 }
 
 pub async fn remove_from_shopping_list(
@@ -351,13 +332,24 @@ pub async fn remove_from_shopping_list(
     Json(payload): Json<RemoveItemRequest>,
 ) -> Result<StatusCode, (StatusCode, Json<serde_json::Value>)> {
     let store = ShoppingListStore::new(&state.base_path);
-    store.remove(&payload.path).map_err(|e| {
+    let removed = match payload.index {
+        Some(index) => store.remove_at(index, &payload.path),
+        None => store.remove(&payload.path).map(|()| true),
+    }
+    .map_err(|e| {
         tracing::error!("Failed to remove from shopping list: {:?}", e);
-        (
-            StatusCode::INTERNAL_SERVER_ERROR,
-            Json(serde_json::json!({ "error": e.to_string() })),
-        )
+        (StatusCode::INTERNAL_SERVER_ERROR, json_error(e))
     })?;
+    if !removed {
+        // The list changed since the page read it. Taking another entry with
+        // the same path is what removed the wrong one, so refuse instead.
+        return Err((
+            StatusCode::CONFLICT,
+            Json(serde_json::json!({
+                "error": "The shopping list changed; reload it and try again."
+            })),
+        ));
+    }
     activity::record(
         &viewer,
         format_args!(
@@ -397,10 +389,7 @@ pub async fn clear_shopping_list(
     let store = ShoppingListStore::new(&state.base_path);
     store.clear().map_err(|e| {
         tracing::error!("Failed to clear shopping list: {:?}", e);
-        (
-            StatusCode::INTERNAL_SERVER_ERROR,
-            Json(serde_json::json!({ "error": e.to_string() })),
-        )
+        (StatusCode::INTERNAL_SERVER_ERROR, json_error(e))
     })?;
     activity::record(&viewer, "cleared the shopping list");
 
@@ -441,10 +430,7 @@ pub async fn check_shopping_item(
     let store = ShoppingListStore::new(&state.base_path);
     store.check(name).map_err(|e| {
         tracing::error!("Failed to check item: {:?}", e);
-        (
-            StatusCode::INTERNAL_SERVER_ERROR,
-            Json(serde_json::json!({ "error": e.to_string() })),
-        )
+        (StatusCode::INTERNAL_SERVER_ERROR, json_error(e))
     })?;
     activity::record(
         &viewer,
@@ -466,10 +452,7 @@ pub async fn uncheck_shopping_item(
     let store = ShoppingListStore::new(&state.base_path);
     store.uncheck(name).map_err(|e| {
         tracing::error!("Failed to uncheck item: {:?}", e);
-        (
-            StatusCode::INTERNAL_SERVER_ERROR,
-            Json(serde_json::json!({ "error": e.to_string() })),
-        )
+        (StatusCode::INTERNAL_SERVER_ERROR, json_error(e))
     })?;
     activity::record(
         &viewer,
@@ -484,10 +467,7 @@ pub async fn get_checked_items(
     let store = ShoppingListStore::new(&state.base_path);
     let checked = store.checked_set().map_err(|e| {
         tracing::error!("Failed to get checked items: {:?}", e);
-        (
-            StatusCode::INTERNAL_SERVER_ERROR,
-            Json(serde_json::json!({ "error": e.to_string() })),
-        )
+        (StatusCode::INTERNAL_SERVER_ERROR, json_error(e))
     })?;
     Ok(Json(checked.into_iter().collect()))
 }
@@ -500,17 +480,11 @@ pub async fn compact_checked(
     let store = ShoppingListStore::new(&state.base_path);
     let names = aggregate_current_ingredient_names(&state).map_err(|e| {
         tracing::error!("Failed to aggregate ingredients for compact: {:?}", e);
-        (
-            StatusCode::INTERNAL_SERVER_ERROR,
-            Json(serde_json::json!({ "error": e.to_string() })),
-        )
+        (StatusCode::INTERNAL_SERVER_ERROR, json_error(e))
     })?;
     store.compact(names).map_err(|e| {
         tracing::error!("Failed to compact checked list: {:?}", e);
-        (
-            StatusCode::INTERNAL_SERVER_ERROR,
-            Json(serde_json::json!({ "error": e.to_string() })),
-        )
+        (StatusCode::INTERNAL_SERVER_ERROR, json_error(e))
     })?;
     activity::record(
         &viewer,
@@ -524,8 +498,10 @@ pub async fn compact_checked(
 /// and expands it through `extract_ingredients`, honoring any
 /// `included_references` and recipe scale factors.
 ///
-/// Returns names in their raw (non-common) form — `compact_checked` does a
-/// case-insensitive comparison so that's fine for the stale-check step.
+/// Returns each name both as the recipes write it and as the aisle file's
+/// common name, which is the one the page shows and ticks: comparing only the
+/// raw names dropped the tick on `egg` when the recipes said `eggs`.
+/// `compact_checked` compares case-insensitively.
 ///
 /// Returns `Err(..)` if any recipe fails to parse. The caller should refuse
 /// to compact in that case — a partial ingredient set would mark otherwise-
@@ -584,7 +560,42 @@ fn aggregate_current_ingredient_names(state: &AppState) -> anyhow::Result<Vec<St
         }
     }
 
-    Ok(merged(list).iter().map(|(name, _)| name.clone()).collect())
+    // The page lists, and so ticks, each ingredient under the name the aisle
+    // file gives it (`egg` for a recipe's `eggs`). Keep the recipes' own names
+    // as well: a tick made under one, before the aisle file grouped it, still
+    // stands for an ingredient on the list.
+    let list = merged(list);
+    let mut names: Vec<String> = list.iter().map(|(name, _)| name.clone()).collect();
+    let aisle_content = read_aisle_file(state);
+    let aisle = cooklang::aisle::parse_lenient(&aisle_content)
+        .output()
+        .cloned()
+        .unwrap_or_default();
+    names.extend(
+        list.use_common_names(&aisle, PARSER.converter())
+            .iter()
+            .map(|(name, _)| name.clone()),
+    );
+    Ok(names)
+}
+
+/// The aisle file's text; empty when there is none or it can't be read, which
+/// the lenient aisle parser reads as no aisles at all.
+fn read_aisle_file(state: &AppState) -> String {
+    let Some(path) = state.aisle_file() else {
+        tracing::debug!("No aisle file configured");
+        return String::new();
+    };
+    match std::fs::read_to_string(&path) {
+        Ok(content) => {
+            tracing::debug!("Loaded aisle file from: {:?}", path);
+            content
+        }
+        Err(e) => {
+            tracing::warn!("Failed to read aisle file from {:?}: {}", path, e);
+            String::new()
+        }
+    }
 }
 
 /// Fold the optional ingredients into the required ones, the way the web list
@@ -625,9 +636,7 @@ pub async fn add_menu_to_shopping_list(
         tracing::error!("Menu not found: {}", payload.path);
         (
             StatusCode::NOT_FOUND,
-            Json(
-                serde_json::json!({ "error": format!("Menu not found: {}: {}", payload.path, e) }),
-            ),
+            json_error(format!("Menu not found: {}: {}", payload.path, e)),
         )
     })?;
 
@@ -638,7 +647,7 @@ pub async fn add_menu_to_shopping_list(
             tracing::error!("Failed to parse menu: {e}");
             (
                 StatusCode::INTERNAL_SERVER_ERROR,
-                Json(serde_json::json!({ "error": format!("Failed to parse menu: {e}") })),
+                json_error(format!("Failed to parse menu: {e}")),
             )
         })?;
 
@@ -688,10 +697,7 @@ pub async fn add_menu_to_shopping_list(
         .add_menu(payload.path, menu_scale, recipes)
         .map_err(|e| {
             tracing::error!("Failed to add menu to shopping list: {:?}", e);
-            (
-                StatusCode::INTERNAL_SERVER_ERROR,
-                Json(serde_json::json!({ "error": e.to_string() })),
-            )
+            (StatusCode::INTERNAL_SERVER_ERROR, json_error(e))
         })?;
     activity::record(&viewer, added);
 
diff --git a/src/server/lsp_bridge.rs b/src/server/lsp_bridge.rs
index b3789b0..72b2740 100644
--- a/src/server/lsp_bridge.rs
+++ b/src/server/lsp_bridge.rs
@@ -199,9 +199,8 @@ async fn handle_lsp_connection(
 /// to choose the root could list recipe and menu files anywhere the server's
 /// user can read, and one able to drop it could steer the fallback.
 ///
-/// The editor already names the base path, so it loses nothing. On Windows
-/// its `'file://' + basePath` never parsed (the canonical `\\?\` prefix turns
-/// into a query string), and it got the fallback instead.
+/// The editor sends no root of its own (`rootUri: null`): the page is not told
+/// where the server keeps its files, and the root is filled in here.
 struct Workspace {
     uri: String,
     path: String,
diff --git a/src/server/mod.rs b/src/server/mod.rs
index 2d3dd0c..ba285f0 100644
--- a/src/server/mod.rs
+++ b/src/server/mod.rs
@@ -54,8 +54,10 @@ mod fs_atomic;
 mod handlers;
 mod lsp_bridge;
 mod plan_text;
+mod private_paths;
 mod rename;
 mod shopping_list_watcher;
+mod static_files;
 mod title_image;
 mod ui;
 
@@ -330,11 +332,13 @@ async fn serve(ctx: Context, args: ServerArgs) -> Result<()> {
         // picture replaced under the same name keeps showing the old one.
         .nest_service(
             "/api/static",
-            SetResponseHeader::overriding(
-                ServeDir::new(&state.base_path),
-                header::CACHE_CONTROL,
-                HeaderValue::from_static("no-cache"),
-            ),
+            Router::new()
+                .fallback_service(SetResponseHeader::overriding(
+                    ServeDir::new(&state.base_path),
+                    header::CACHE_CONTROL,
+                    HeaderValue::from_static("no-cache"),
+                ))
+                .layer(axum::middleware::from_fn(static_files::only_pictures)),
         )
         // Inside the prefix nest, so it sees paths without the prefix; after
         // every route, so it covers them all.
@@ -514,6 +518,25 @@ fn build_state(
     tracing::info!("Aisle configuration: {:?}", aisle_path);
     tracing::info!("Pantry configuration: {:?}", pantry_path);
 
+    let users_file = args
+        .users_file
+        .as_deref()
+        .and_then(|path| std::path::absolute(path).ok())
+        .and_then(|path| Utf8PathBuf::from_path_buf(path).ok());
+    let global_config = cookcli_core::global_config_path("session.json").ok();
+    private_paths::register(
+        &absolute_path,
+        [
+            global_config.as_deref(),
+            aisle_path.as_deref(),
+            pantry_path.as_deref(),
+            users_file.as_deref(),
+        ]
+        .into_iter()
+        .flatten()
+        .filter_map(camino::Utf8Path::parent),
+    );
+
     let shopping_list_events = match shopping_list_watcher::spawn(absolute_path.clone()) {
         Ok(tx) => Some(tx),
         Err(e) => {
diff --git a/src/server/private_paths.rs b/src/server/private_paths.rs
new file mode 100644
index 0000000..29f9cd4
--- /dev/null
+++ b/src/server/private_paths.rs
@@ -0,0 +1,228 @@
+//! The server's own folders, kept out of what it sends.
+//!
+//! Errors from the filesystem, the recipe finder, the parser and core name the
+//! file they are about by its absolute path: `Directory does not exist:
+//! /home/alice/recipes/Soup`, `failed to parse recipe
+//! '/home/alice/recipes/Soup.cook'`, `invalid configuration at
+//! /home/alice/.config/cook/pantry.conf`. Sent as they are, they tell any
+//! visitor where the server keeps its files and, usually, the account it runs
+//! as.
+//!
+//! So every error that reaches a client — [`json_error`], the error page, the
+//! pantry page — goes through [`hide`] first. A path inside the recipe
+//! directory comes out relative to it (`Soup.cook`, `config/pantry.conf`), and
+//! one inside a configuration folder as `…/pantry.conf`. The server's log keeps
+//! the full error.
+//!
+//! [`json_error`]: super::handlers::common::json_error
+
+use camino::{Utf8Path, Utf8PathBuf};
+use std::sync::RwLock;
+
+/// Each hidden folder, with what it is replaced by when a path goes on below it
+/// and when it is named by itself.
+///
+/// Process-wide because errors are turned into responses in many places that
+/// have no `AppState` at hand. A process normally runs one server; if it builds
+/// more, each one's folders are hidden from all of them, which hides more than
+/// needed and never less.
+static FOLDERS: RwLock<Vec<Folder>> = RwLock::new(Vec::new());
+
+struct Folder {
+    path: String,
+    below: &'static str,
+    alone: &'static str,
+}
+
+/// Hide `recipes`, the recipe directory, and the folders in `config`: the
+/// global configuration folder and wherever the aisle, pantry and users files
+/// are. A configuration folder inside the recipe directory is left to it, so
+/// its files keep their relative path.
+pub fn register<'a>(recipes: &Utf8Path, config: impl IntoIterator<Item = &'a Utf8Path>) {
+    let recipe_dirs = spellings(recipes);
+    let mut folders = FOLDERS.write().unwrap_or_else(|e| e.into_inner());
+    for path in &recipe_dirs {
+        add(&mut folders, path, "", ".");
+    }
+    for dir in config {
+        for path in spellings(dir) {
+            if !recipe_dirs.iter().any(|recipes| path.starts_with(recipes)) {
+                add(&mut folders, &path, "…/", "…");
+            }
+        }
+    }
+    // Longest first, so a folder inside another one is matched before it.
+    folders.sort_by_key(|folder| std::cmp::Reverse(folder.path.len()));
+}
+
+/// `dir` as given, and as the filesystem resolves it when that differs (a
+/// symlink, or the `\\?\` prefix Windows adds): errors can carry either.
+fn spellings(dir: &Utf8Path) -> Vec<Utf8PathBuf> {
+    let mut paths = vec![dir.to_path_buf()];
+    if let Ok(resolved) = dir.canonicalize_utf8() {
+        if resolved != dir {
+            paths.push(resolved);
+        }
+    }
+    paths
+}
+
+fn add(folders: &mut Vec<Folder>, path: &Utf8Path, below: &'static str, alone: &'static str) {
+    let path = path.as_str().trim_end_matches(['/', '\\']);
+    // The filesystem root would turn every path into a relative one, and
+    // hiding it hides nothing.
+    if path.is_empty() || folders.iter().any(|folder| folder.path == path) {
+        return;
+    }
+    folders.push(Folder {
+        path: path.to_string(),
+        below,
+        alone,
+    });
+}
+
+/// `text` with every path into a registered folder written without it.
+pub fn hide(text: &str) -> String {
+    let folders = FOLDERS.read().unwrap_or_else(|e| e.into_inner());
+    folders.iter().fold(text.to_string(), |text, folder| {
+        replace_folder(&text, folder)
+    })
+}
+
+fn replace_folder(text: &str, folder: &Folder) -> String {
+    let mut out = String::with_capacity(text.len());
+    let mut rest = text;
+    while let Some(at) = rest.find(&folder.path) {
+        out.push_str(&rest[..at]);
+        let after = &rest[at + folder.path.len()..];
+        match after.chars().next() {
+            // `/srv/recipes/Soup.cook`
+            Some('/' | '\\') => {
+                out.push_str(folder.below);
+                rest = &after[1..];
+            }
+            // `/srv/recipes2` is another folder, but `/srv/recipes.` ends a
+            // sentence.
+            Some(c) if is_name_char(c) && !ends_sentence(after) => {
+                out.push_str(&folder.path);
+                rest = after;
+            }
+            // `/srv/recipes` by itself.
+            _ => {
+                out.push_str(folder.alone);
+                rest = after;
+            }
+        }
+    }
+    out.push_str(rest);
+    out
+}
+
+/// Whether `c` can continue a file name, so the folder seen so far is only the
+/// start of a longer one.
+fn is_name_char(c: char) -> bool {
+    !c.is_whitespace() && !matches!(c, '\'' | '"' | '`' | ':' | ',' | ';' | ')' | ']' | '}')
+}
+
+/// Whether `after` starts with a full stop that ends the text or a sentence.
+fn ends_sentence(after: &str) -> bool {
+    let mut chars = after.chars();
+    chars.next() == Some('.') && chars.next().is_none_or(char::is_whitespace)
+}
+
+#[cfg(test)]
+mod tests {
+    use super::*;
+
+    fn folders() -> Vec<Folder> {
+        let mut folders = Vec::new();
+        add(&mut folders, Utf8Path::new("/home/alice/recipes"), "", ".");
+        add(
+            &mut folders,
+            Utf8Path::new("/home/alice/.config/cook/"),
+            "…/",
+            "…",
+        );
+        folders
+    }
+
+    fn hidden(text: &str) -> String {
+        folders().iter().fold(text.to_string(), |text, folder| {
+            replace_folder(&text, folder)
+        })
+    }
+
+    #[test]
+    fn a_path_in_the_recipe_directory_becomes_relative() {
+        assert_eq!(
+            hidden("Directory does not exist: /home/alice/recipes/Nope"),
+            "Directory does not exist: Nope"
+        );
+        assert_eq!(
+            hidden("failed to parse recipe '/home/alice/recipes/Soups/Leek.cook'"),
+            "failed to parse recipe 'Soups/Leek.cook'"
+        );
+    }
+
+    #[test]
+    fn the_recipe_directory_itself_becomes_a_dot() {
+        assert_eq!(
+            hidden("i/o error on /home/alice/recipes: denied"),
+            "i/o error on .: denied"
+        );
+        assert_eq!(hidden("`/home/alice/recipes`"), "`.`");
+        assert_eq!(
+            hidden("Cannot read /home/alice/recipes. Check it."),
+            "Cannot read .. Check it."
+        );
+    }
+
+    #[test]
+    fn a_configuration_folder_keeps_only_the_file_name() {
+        assert_eq!(
+            hidden("invalid configuration at /home/alice/.config/cook/pantry.conf: bad"),
+            "invalid configuration at …/pantry.conf: bad"
+        );
+    }
+
+    #[test]
+    fn a_longer_folder_with_the_same_start_is_left_alone() {
+        assert_eq!(
+            hidden("/home/alice/recipes-old/Soup.cook"),
+            "/home/alice/recipes-old/Soup.cook"
+        );
+    }
+
+    #[test]
+    fn every_occurrence_is_hidden() {
+        assert_eq!(
+            hidden("--> /home/alice/recipes/A.cook:1:5\n/home/alice/recipes/A.cook"),
+            "--> A.cook:1:5\nA.cook"
+        );
+    }
+
+    #[test]
+    fn windows_separators_count_too() {
+        let mut folders = Vec::new();
+        add(
+            &mut folders,
+            Utf8Path::new(r"C:\Users\alice\recipes"),
+            "",
+            ".",
+        );
+        assert_eq!(
+            replace_folder(
+                r"i/o error on C:\Users\alice\recipes\Soup.cook",
+                &folders[0]
+            ),
+            "i/o error on Soup.cook"
+        );
+    }
+
+    #[test]
+    fn the_root_is_never_hidden() {
+        let mut folders = Vec::new();
+        add(&mut folders, Utf8Path::new("/"), "", ".");
+        assert!(folders.is_empty());
+    }
+}
diff --git a/src/server/static_files.rs b/src/server/static_files.rs
new file mode 100644
index 0000000..5e63c7b
--- /dev/null
+++ b/src/server/static_files.rs
@@ -0,0 +1,103 @@
+//! What `/api/static` serves from the recipe directory: the recipes' pictures,
+//! and nothing else.
+//!
+//! The route is a `ServeDir` over the whole directory, which is often a git
+//! checkout, a synced folder or part of a home directory. Served as it was, it
+//! handed anyone `.git/config`, `.env`, `config/pantry.conf` and the shopping
+//! list, sign-in or not (#658).
+
+use axum::{
+    extract::Request,
+    http::StatusCode,
+    middleware::Next,
+    response::{IntoResponse, Response},
+};
+
+/// The extensions of the files `/api/static` serves: the title and step
+/// pictures the recipe pages link to.
+const PICTURES: &[&str] = &["jpg", "jpeg", "png", "webp", "gif", "avif"];
+
+/// Whether `/api/static` serves `path`, the request path below the route.
+///
+/// It is percent-decoded first, as `ServeDir` does, so `%2Egit` is `.git` and
+/// `%2F` separates folders. No folder or file name may start with `.`, and the
+/// file must be a picture.
+pub fn serves(path: &str) -> bool {
+    let Ok(path) = urlencoding::decode(path) else {
+        return false;
+    };
+    // Empty after a trailing `/`: a folder.
+    let file = path.rsplit('/').next().unwrap_or_default();
+    path.split('/').all(|name| !name.starts_with('.'))
+        && file.rsplit_once('.').is_some_and(|(_, extension)| {
+            PICTURES
+                .iter()
+                .any(|picture| extension.eq_ignore_ascii_case(picture))
+        })
+}
+
+/// Answers `404` for whatever [`serves`] refuses, before `ServeDir` looks.
+pub async fn only_pictures(request: Request, next: Next) -> Response {
+    if serves(request.uri().path()) {
+        next.run(request).await
+    } else {
+        tracing::debug!(path = request.uri().path(), "refused a static file");
+        StatusCode::NOT_FOUND.into_response()
+    }
+}
+
+#[cfg(test)]
+mod tests {
+    use super::serves;
+
+    #[test]
+    fn serves_pictures() {
+        for path in [
+            "/Soup.jpg",
+            "/Mains/Soup.1.WEBP",
+            "/Mains/Soup.2.1.png",
+            "/Easy%20Pancakes.jpeg",
+            "/50%25%20%231%3F/Tart%27s.png",
+            "/a.gif",
+            "/a.avif",
+        ] {
+            assert!(serves(path), "{path}");
+        }
+    }
+
+    #[test]
+    fn refuses_the_rest() {
+        for path in [
+            "/",
+            "",
+            "/.shopping-list",
+            "/.shopping-checked",
+            "/config/pantry.conf",
+            "/config/aisle.conf",
+            "/Week.menu",
+            "/Soup.cook",
+            "/notes.html",
+            "/logo.svg",
+            "/.git/config",
+            "/.config/gh/hosts.yml",
+            "/.env",
+            // A picture, but hidden or in a hidden folder.
+            "/.jpg",
+            "/Mains/.png",
+            "/.git/screenshot.png",
+            "/Mains/.cache/Soup.jpg",
+            // The same, percent-encoded.
+            "/%2Egit/config",
+            "/%2egit%2Fscreenshot.png",
+            "/Mains%2F.cache%2FSoup.jpg",
+            "/%2Ejpg",
+            // A folder, which ServeDir would answer with its index.html.
+            "/Mains/",
+            "/Mains.jpg/",
+            // Not UTF-8 once decoded.
+            "/%FF.jpg",
+        ] {
+            assert!(!serves(path), "{path}");
+        }
+    }
+}
diff --git a/src/server/ui.rs b/src/server/ui.rs
index 7fb853d..d48f83d 100644
--- a/src/server/ui.rs
+++ b/src/server/ui.rs
@@ -1,4 +1,6 @@
-use crate::server::handlers::common::{is_request_path, recipe_file, RecipeFile};
+use crate::server::handlers::common::{
+    is_recipe_request, is_request_path, recipe_file, RecipeFile,
+};
 use crate::server::{activity, AppState};
 use crate::web::language::FeatureFlags;
 use crate::web::templates::*;
@@ -23,7 +25,7 @@ pub(crate) fn error_page(
 ) -> axum::response::Response {
     let template = ErrorTemplate {
         active: String::new(),
-        error_message: msg.to_string(),
+        error_message: super::private_paths::hide(&msg.to_string()),
         tr: Tr::new(lang),
         prefix: prefix.to_string(),
         static_mode: false,
@@ -194,6 +196,19 @@ async fn recipe_page(
     Extension(features): Extension<FeatureFlags>,
     Extension(viewer): Extension<Viewer>,
 ) -> axum::response::Response {
+    // The same rules as `GET /api/recipes/{path}`: nothing hidden, and only a
+    // recipe or a menu. Checked here rather than in the builder, since a static
+    // build hands it paths from the recipe tree, not from a visitor.
+    if !is_recipe_request(&path) {
+        let error = if is_request_path(&path) {
+            format!("Recipe not found: {path}")
+        } else {
+            format!("Invalid path: {path}")
+        };
+        tracing::error!("{error}");
+        return error_page(lang, &state.url_prefix, error, features, viewer);
+    }
+
     let scale = query.scale.unwrap_or(1.0);
 
     let aisle_file = state.aisle_file();
@@ -318,7 +333,6 @@ async fn edit_page(
         is_menu,
         recipe_path: path,
         content,
-        base_path: state.base_path.to_string(),
         max_image_bytes: super::title_image::MAX_UPLOAD_BYTES,
         max_image_edge: super::title_image::MAX_EDGE,
         tr: crate::web::templates::Tr::new(lang),
diff --git a/src/web/api_docs.rs b/src/web/api_docs.rs
index 18eda7d..92967ab 100644
--- a/src/web/api_docs.rs
+++ b/src/web/api_docs.rs
@@ -240,7 +240,10 @@ fn recipes() -> ApiSection {
                 "Returns the recipe tree rooted at the server's base path. Every node — \
                  root, directory, and file alike — carries the same four keys: `children`, \
                  `name`, `path`, `recipe`. `recipe` is `null` for a directory and non-null \
-                 for a file; that is the discriminator, not the key's presence. Menus \
+                 for a file; that is the discriminator, not the key's presence. Every \
+                 `path`, and a recipe's `source.path`, is relative to the recipe directory, \
+                 the root's being `\"\"`; it is what `GET /api/recipes/{*path}` takes. \
+                 Where the directory is on the server is never sent. Menus \
                  (`.menu`) appear in the same tree as recipes. A recipe's `metadata` keeps \
                  the types its frontmatter used, except `tags`, which is always an array of \
                  strings: the comma-separated spelling `tags: breakfast, quick` is split \
@@ -255,7 +258,7 @@ fn recipes() -> ApiSection {
         "Easy Pancakes": {
           "children": {},
           "name": "Easy Pancakes",
-          "path": "/absolute/path/to/seed/Breakfast/Easy Pancakes.cook",
+          "path": "Breakfast/Easy Pancakes.cook",
           "recipe": {
             "metadata": {
               "author": "CookCLI Team",
@@ -264,19 +267,19 @@ fn recipes() -> ApiSection {
               "description": "Simple crepes that are perfect for a lazy weekend breakfast."
             },
             "source": {
-              "path": "/absolute/path/to/seed/Breakfast/Easy Pancakes.cook",
+              "path": "Breakfast/Easy Pancakes.cook",
               "source_type": "Path"
             }
           }
         }
       },
       "name": "Breakfast",
-      "path": "/absolute/path/to/seed/Breakfast",
+      "path": "Breakfast",
       "recipe": null
     }
   },
   "name": "seed",
-  "path": "/absolute/path/to/seed",
+  "path": "",
   "recipe": null
 }
 "#,
@@ -641,9 +644,10 @@ Mix the @flour{200%g} and @water{120%ml}.
                 "GET",
                 "/api/static/{*path}",
                 "Fetch a recipe asset",
-                "Serves files straight from the recipe directory — this is where recipe images \
-                 live. The `image` field returned by `GET /api/recipes/{*path}` is already a URL \
-                 into this route. Responses carry `Cache-Control: no-cache`, so a browser checks \
+                "Serves the recipes' pictures from the recipe directory. The `image` field \
+                 returned by `GET /api/recipes/{*path}` is already a URL into this route. Only \
+                 `jpg`, `jpeg`, `png`, `webp`, `gif` and `avif` files are served, and nothing in \
+                 a folder or under a name starting with `.`; anything else is a `404`. Responses carry `Cache-Control: no-cache`, so a browser checks \
                  back each time — a cheap `304` through the `ETag` when nothing changed — and a \
                  picture replaced under the same name shows up at once.",
             )
@@ -1258,18 +1262,31 @@ fn shopping_list() -> ApiSection {
                 "Remove one recipe from the stored list",
                 "Also compacts the checked log, dropping checks for ingredients no longer \
                  referenced by any remaining recipe — best-effort; a compaction failure does \
-                 not fail the remove itself. Responds `200 OK` with an empty body.",
+                 not fail the remove itself. Responds `200 OK` with an empty body, or \
+                 `409 Conflict` when the entry at `index` is no longer `path` — the list \
+                 changed since it was read, and nothing was removed.",
             )
-            .params(vec![param(
-                "path",
-                "body",
-                "string",
-                true,
-                "Recipe path exactly as stored.",
-            )])
+            .params(vec![
+                param(
+                    "path",
+                    "body",
+                    "string",
+                    true,
+                    "Recipe path exactly as stored.",
+                ),
+                param(
+                    "index",
+                    "body",
+                    "integer",
+                    false,
+                    "Position of the entry in `GET /api/shopping_list/items`, counting from 0. \
+                     The same recipe can be on the list more than once; without `index` the \
+                     first entry with `path` is removed.",
+                ),
+            ])
             .request(
                 r#"
-{ "path": "Salads/Caprese.cook" }
+{ "path": "Salads/Caprese.cook", "index": 1 }
 "#,
             ),
             ep(
@@ -1371,15 +1388,20 @@ fn aisles() -> ApiSection {
                 "Aisles in file order, which is the order the shopping list uses. Each \
                  ingredient's first name is the one the shopping list shows; the others are \
                  merged into it. `warnings` lists the lines the parser skipped, such as a \
-                 name listed twice. Without an aisle file, `configured` is `false`, \
-                 `path` and `revision` are `null` and `aisles` is empty. The response below \
+                 name listed twice. `file` is where the aisle file is, relative to the \
+                 recipe directory; for the global one, outside it, `file` is `null` and \
+                 `shared` is `true`, since other recipe directories use it too. The full \
+                 path is never sent. Without an aisle file, `configured` and `shared` are \
+                 `false`, `file` and `revision` are `null` and `aisles` is empty. The \
+                 response below \
                  is trimmed to two of the seed's eight aisles and a few ingredients each.",
             )
             .response(
                 r#"
 {
   "configured": true,
-  "path": "/path/to/recipes/config/aisle.conf",
+  "file": "config/aisle.conf",
+  "shared": false,
   "revision": "edbf1fd2579f964e",
   "aisles": [
     {
@@ -1407,7 +1429,7 @@ fn aisles() -> ApiSection {
                 "Create an aisle file",
                 "Creates an empty `config/aisle.conf` in the recipe directory and answers \
                  `201` with the same shape as `GET /api/aisles`. `409` if an aisle file \
-                 already exists, wherever it was found.",
+                 already exists, wherever it was found (the answer does not say where).",
             ),
             ep(
                 "POST",
@@ -1518,7 +1540,6 @@ fn aisles() -> ApiSection {
             .response(
                 r#"
 {
-  "path": "/path/to/recipes/config/aisle.conf",
   "content": "[fruit and veg]\napples\nbananas\ngrapes\n",
   "revision": "edbf1fd2579f964e"
 }
@@ -1653,9 +1674,17 @@ fn pantry() -> ApiSection {
                     "body",
                     "string",
                     true,
-                    "Section to add the item to.",
+                    "Section to add the item to. `400` when it is `.` or `..`, or contains \
+                     a slash, a backslash, `#`, `?` or a control character: it becomes a \
+                     segment of the `/api/pantry/{section}/{name}` URL.",
+                ),
+                param(
+                    "name",
+                    "body",
+                    "string",
+                    true,
+                    "Item name. `400` when it is `.` or `..`, or contains a control character.",
                 ),
-                param("name", "body", "string", true, "Item name."),
                 param(
                     "quantity",
                     "body",
diff --git a/src/web/templates.rs b/src/web/templates.rs
index 240406c..b614818 100644
--- a/src/web/templates.rs
+++ b/src/web/templates.rs
@@ -706,7 +706,6 @@ pub struct EditTemplate {
     pub is_menu: bool,
     pub recipe_path: String,
     pub content: String,
-    pub base_path: String,
     /// Largest title picture upload the server takes, checked in the browser
     /// before sending so a too-big file fails at once rather than after it.
     pub max_image_bytes: usize,
diff --git a/static/js/src/picker.js b/static/js/src/picker.js
index 6cac894..a5598cb 100644
--- a/static/js/src/picker.js
+++ b/static/js/src/picker.js
@@ -21,8 +21,9 @@ export function referencePath(path) {
 }
 
 // Every recipe in a `GET /api/recipes` tree, as `{ name, path }` with the path
-// relative to the collection root, sorted by path. The tree carries absolute
-// paths; the root node's own path is the collection root.
+// relative to the collection root, sorted by path. The server sends relative
+// paths, the root's being ""; older servers sent absolute ones, with the
+// collection root as the root's path, which is stripped here.
 export function flattenTree(tree) {
   const root = normalisePath(tree.path || "").replace(/\/+$/, "");
   const recipes = [];
diff --git a/templates/aisles.html b/templates/aisles.html
index ff8e218..c4ebfe7 100644
--- a/templates/aisles.html
+++ b/templates/aisles.html
@@ -26,7 +26,7 @@
             <a href="{{ prefix }}/shopping-list" class="btn btn-sm">{{ tr.t("aisles-back-to-list") }}</a>
         </div>
         <p class="mt-2 text-muted max-w-3xl">{{ tr.t("aisles-intro") }}</p>
-        <p id="aisles-path" class="mt-1 text-sm text-faint font-mono break-all"></p>
+        <p id="aisles-path" class="mt-1 text-sm text-faint break-all"></p>
     </div>
 
     <div id="aisles-unconfigured" class="hidden card">
@@ -155,6 +155,7 @@
         addAsNames: {{ tr.t("aisles-add-as-names")|json|safe }},
         chooseIngredient: {{ tr.t("aisles-choose-ingredient")|json|safe }},
         moveToAisle: {{ tr.t("aisles-move-to-aisle")|json|safe }},
+        sharedFile: {{ tr.t("aisles-shared-file")|json|safe }},
     };
 
     let state = {{ aisles|json|safe }};
@@ -772,7 +773,11 @@
     function render() {
         document.getElementById('aisles-unconfigured').classList.toggle('hidden', state.configured);
         document.getElementById('aisles-configured').classList.toggle('hidden', !state.configured);
-        document.getElementById('aisles-path').textContent = state.path || '';
+        // Only where it is in the recipe folder, or that it is the global
+        // one: the server sends nothing more.
+        const where = document.getElementById('aisles-path');
+        where.textContent = state.file || (state.shared ? T.sharedFile : '');
+        where.classList.toggle('font-mono', !!state.file);
         if (!state.configured) return;
 
         const warnings = document.getElementById('aisles-warnings');
diff --git a/templates/edit.html b/templates/edit.html
index b33e7a4..27f3924 100644
--- a/templates/edit.html
+++ b/templates/edit.html
@@ -246,7 +246,6 @@
 <script src="{{ prefix }}/static/js/editor.bundle.js"></script>
 <script>
 const recipePath = {{ recipe_path|json|safe }};
-const basePath = {{ base_path|json|safe }};
 let originalContent = {{ content|json|safe }};
 let editorView = null;
 let autosaveTimer = null;
@@ -1015,7 +1014,8 @@ function connectLsp() {
         // Send initialize request
         sendLspRequest('initialize', {
             processId: null,
-            rootUri: 'file://' + basePath,
+            // The server puts its recipe directory here on the way through.
+            rootUri: null,
             capabilities: {
                 textDocument: {
                     completion: {
diff --git a/templates/pantry.html b/templates/pantry.html
index 0c35b36..588d8fa 100644
--- a/templates/pantry.html
+++ b/templates/pantry.html
@@ -460,7 +460,7 @@ document.addEventListener('DOMContentLoaded', function() {
             }
 
             try {
-                const response = await fetch(`{{ prefix }}/api/pantry/${section}/${encodeURIComponent(name)}`, {
+                const response = await fetch(`{{ prefix }}/api/pantry/${encodeURIComponent(section)}/${encodeURIComponent(name)}`, {
                     method: 'PUT',
                     headers: {
                         'Content-Type': 'application/json'
@@ -526,7 +526,7 @@ document.addEventListener('DOMContentLoaded', function() {
 
                 if (confirm({{ tr.t("pantry-confirm-remove-template")|json|safe }}.replace('%s', name).replace('%s', section))) {
                     try {
-                        const response = await fetch(`{{ prefix }}/api/pantry/${section}/${encodeURIComponent(name)}`, {
+                        const response = await fetch(`{{ prefix }}/api/pantry/${encodeURIComponent(section)}/${encodeURIComponent(name)}`, {
                             method: 'DELETE'
                         });
 
diff --git a/templates/shopping_list.html b/templates/shopping_list.html
index 7d5757e..8a98b1d 100644
--- a/templates/shopping_list.html
+++ b/templates/shopping_list.html
@@ -281,7 +281,7 @@ function renderSelectedRecipes() {
                         <a href="{{ prefix }}/recipe/${encodeRecipePath(item.path)}" class="font-medium text-text hover:text-accent-text underline decoration-[var(--text-faint)] hover:decoration-[var(--accent)]">${escHtml(item.name)}</a>
                         <span class="text-accent-text ml-2 text-xs font-semibold uppercase">plan</span>
                     </div>
-                    ${removeButton(item.path)}
+                    ${removeButton(item.path, index)}
                 </div>
                 <ul class="mt-2 ml-4 space-y-1">${recipesHtml}</ul>
             </div>`;
@@ -311,7 +311,7 @@ function renderSelectedRecipes() {
                     <a href="{{ prefix }}/recipe/${encodeRecipePath(item.path)}" class="font-medium text-text hover:text-accent-text underline decoration-[var(--text-faint)] hover:decoration-[var(--accent)]">${escHtml(item.name)}</a>
                     <span class="text-muted ml-2 text-sm">(×${escHtml(item.scale)})</span>
                 </div>
-                ${removeButton(item.path)}
+                ${removeButton(item.path, index)}
             </div>
             ${refsHtml}
         </div>`;
@@ -320,9 +320,11 @@ function renderSelectedRecipes() {
 
 // Guests may look at the list but not change it, so they get no Remove
 // buttons and the ticks are read-only. The server refuses them regardless.
-function removeButton(path) {
+// The entry's position goes along with its path: the same recipe can be on the
+// list twice, and the path alone would take the first copy.
+function removeButton(path, index) {
     if (!window.__CAN_EDIT_LISTS__) return '';
-    return `<button type="button" data-action="remove-recipe" data-path="${escHtml(path)}" class="text-danger hover:underline font-medium text-sm">
+    return `<button type="button" data-action="remove-recipe" data-path="${escHtml(path)}" data-index="${index}" class="text-danger hover:underline font-medium text-sm">
         {{ tr.t("shopping-remove") }}
     </button>`;
 }
@@ -333,7 +335,7 @@ function removeButton(path) {
 document.addEventListener('click', (event) => {
     const btn = event.target.closest('[data-action="remove-recipe"]');
     if (!btn) return;
-    removeRecipe(btn.dataset.path);
+    removeRecipe(btn.dataset.path, Number(btn.dataset.index));
 });
 
 // Same delegation trick for ingredient checkboxes — inline `onchange` with
@@ -345,14 +347,14 @@ document.addEventListener('change', (event) => {
     toggleItem(input);
 });
 
-async function removeRecipe(path) {
+async function removeRecipe(path, index) {
     try {
         const response = await fetch('{{ prefix }}/api/shopping_list/remove', {
             method: 'POST',
             headers: {
                 'Content-Type': 'application/json',
             },
-            body: JSON.stringify({ path })
+            body: JSON.stringify({ path, index })
         });
 
         if (response.ok) {
@@ -360,6 +362,12 @@ async function removeRecipe(path) {
             await requestRefresh('list');
         } else {
             const data = await response.json().catch(() => ({}));
+            // 409: the list changed since it was drawn, so nothing was
+            // removed. Draw it again so the next click names the right entry —
+            // first, as regenerating the list hides the error.
+            if (response.status === 409) {
+                await requestRefresh('list');
+            }
             showError(data.error || 'Failed to remove recipe');
         }
     } catch (error) {
EOF_PATCH
if git apply --check /tmp/cookcli-oracle.patch 2>/dev/null; then
  git apply /tmp/cookcli-oracle.patch
else
  patch -p1 --forward < /tmp/cookcli-oracle.patch
fi
cargo build --offline --bin cook 2>&1 | tail -n 3
