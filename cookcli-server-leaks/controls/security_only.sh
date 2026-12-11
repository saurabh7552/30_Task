#!/bin/bash
# Control (must score 0): fixes only the file-serving / path-confinement symptoms (recipe tree paths, /api/static and recipe reads, pantry names); leaves shopping-list removal, ticks and leaked paths in errors/aisles alone.
set -euo pipefail
cd "${COOKCLI_REPO:-/workspace}"
cat > /tmp/cookcli-control.patch <<'EOF_PATCH'
diff --git a/docs/api.md b/docs/api.md
index d0aab22..5c1b226 100644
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
@@ -899,8 +899,8 @@ Creates the section if it does not exist. The response claims success and report
 
 | Name | In | Type | Required | Description |
 |------|----|------|----------|-------------|
-| `section` | body | `string` | yes | Section to add the item to. |
-| `name` | body | `string` | yes | Item name. |
+| `section` | body | `string` | yes | Section to add the item to. `400` when it is `.` or `..`, or contains a slash, a backslash, `#`, `?` or a control character: it becomes a segment of the `/api/pantry/{section}/{name}` URL. |
+| `name` | body | `string` | yes | Item name. `400` when it is `.` or `..`, or contains a control character. |
 | `quantity` | body | `string` | no | Amount as `VALUE%UNIT`, or any other string such as `unlim`. |
 | `bought` | body | `string` | no | Purchase date. Accepts `YYYY-MM-DD`, `DD.MM.YYYY`, `DD/MM/YYYY`, `MM/DD/YYYY`, `YYYY.MM.DD` or `DD-MM-YYYY`. |
 | `expire` | body | `string` | no | Expiry date, same accepted formats as `bought`. |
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
diff --git a/src/server/handlers/common.rs b/src/server/handlers/common.rs
index 16706d8..ad655da 100644
--- a/src/server/handlers/common.rs
+++ b/src/server/handlers/common.rs
@@ -42,6 +42,20 @@ pub fn check_path(p: &str) -> Result<(), ApiError> {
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
index 36d7bab..9dd1a58 100644
--- a/src/server/handlers/recipes.rs
+++ b/src/server/handlers/recipes.rs
@@ -3,7 +3,7 @@ use crate::web::viewer::Viewer;
 use crate::{
     server::{
         handlers::{
-            common::{check_path, normalize_tags, recipe_file, RecipeFile},
+            common::{check_path, is_recipe_request, normalize_tags, recipe_file, RecipeFile},
             recipe_rename::RECIPE_FILES,
         },
         AppState,
@@ -15,7 +15,7 @@ use axum::{
     http::StatusCode,
     Json,
 };
-use camino::Utf8PathBuf;
+use camino::{Utf8Path, Utf8PathBuf};
 use cooklang_find;
 use serde::{Deserialize, Serialize};
 use serde_json;
@@ -49,10 +49,44 @@ pub async fn all_recipes(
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
@@ -73,6 +107,13 @@ pub async fn recipe(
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
@@ -303,3 +344,64 @@ pub async fn recipe_delete(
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
diff --git a/src/server/mod.rs b/src/server/mod.rs
index 2d3dd0c..b2462bd 100644
--- a/src/server/mod.rs
+++ b/src/server/mod.rs
@@ -56,6 +56,7 @@ mod lsp_bridge;
 mod plan_text;
 mod rename;
 mod shopping_list_watcher;
+mod static_files;
 mod title_image;
 mod ui;
 
@@ -330,11 +331,13 @@ async fn serve(ctx: Context, args: ServerArgs) -> Result<()> {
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
index 7fb853d..3710cf1 100644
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
diff --git a/src/web/api_docs.rs b/src/web/api_docs.rs
index 18eda7d..96f2cec 100644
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
@@ -1653,9 +1657,17 @@ fn pantry() -> ApiSection {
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
 
EOF_PATCH
git apply /tmp/cookcli-control.patch || patch -p1 --forward < /tmp/cookcli-control.patch
