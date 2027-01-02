// Copyright 2026 Open Rattle contributors
// SPDX-License-Identifier: Apache-2.0
// Modified by the Guizo project, 2026.

//! A part of E291: a mount over a name in a module whose body does not parse.

use antt_elab::session::{CheckOptions, check_with, resolver_for};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

struct TempDir {
    root: PathBuf,
}

impl TempDir {
    fn new(tag: &str) -> Self {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let id = NEXT.fetch_add(1, Ordering::Relaxed);
        let root =
            std::env::temp_dir().join(format!("antt-e291-{tag}-{}-{id}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root).expect("create temp root");
        Self { root }
    }

    fn write(&self, rel: &str, text: &str) -> PathBuf {
        let p = self.root.join(rel);
        if let Some(parent) = p.parent() {
            std::fs::create_dir_all(parent).expect("create parent dirs");
        }
        std::fs::write(&p, text).expect("write file");
        p
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.root);
    }
}

#[cfg(unix)]
fn check_single_file(file: &Path) -> Result<(), String> {
    let file = file.to_path_buf();
    antt_terms::with_large_stack(move |stack| {
        let (name, mut resolve) = resolver_for(&file, stack)?;
        let src = std::fs::read_to_string(&file).map_err(|e| e.to_string())?;
        let c = check_with(&src, &name, &mut *resolve, CheckOptions::on(stack));
        if let Some(e) = c.stopped {
            return Err(e.words().into_owned());
        }
        for d in &c.decls {
            if let Some(e) = d.errors.first() {
                return Err(e.words().into_owned());
            }
        }
        Ok(())
    })
}

/// A module's header parses and its body does not. A block in it was not seen, so the library that is mounted at its name stood for it.
#[cfg(unix)]
#[test]
fn mount_over_a_block_of_a_module_whose_body_does_not_parse_is_refused() {
    let tmp = TempDir::new("broken-body");
    tmp.write(
        "base/antt-project.json",
        r#"{ "name": "base", "src": "src" }"#,
    );
    tmp.write("base/src/Lib.antt", "pub mod Bad\n");
    tmp.write(
        "dep/antt-project.json",
        r#"{ "name": "dep", "src": "src" }"#,
    );
    tmp.write("dep/src/Lib.antt", "pub data U : Type 0 where\n  u : U\n");
    tmp.write(
        "app/antt-project.json",
        r#"{ "name": "app", "src": "src", "mounts": { "base": "../base", "base.Bad.Sub": "../dep" } }"#,
    );
    tmp.write("app/src/Lib.antt", "pub mod App\n");
    let app = tmp.write(
        "app/src/App.antt",
        "from base.Bad.Sub use U, u\n\ny : U\ny = u\n",
    );
    let block = "pub mod Sub where\n  pub data U : Type 0 where\n";
    let unread = "z : (\n";
    let check = |bad: &str| {
        tmp.write("base/src/Bad.antt", bad);
        check_single_file(&app)
    };
    let said = check(block).expect_err("the block has the mount's name");
    assert!(said.contains("move the mount"), "{said}");
    let said = check(&format!("{block}{unread}")).expect_err("the block is there, unseen");
    assert!(said.contains("never closed"), "it does not say why: {said}");
    let hidden = [
        format!("{block}{unread}"),
        format!("{block}pub mod (\n"),
        format!("{block}z : Type 1\nz = \"\n"),
        format!("pub data Sub : Type 0 where\n{unread}"),
        format!("pub mod «Sub» where\n  pub data U : Type 0 where\n{unread}"),
    ];
    for bad in &hidden {
        let said = check(bad).expect_err(bad);
        let names_it = said.contains("cannot see") && said.contains("`Sub`");
        let its_file = Path::new("base").join("src").join("Bad.antt");
        assert!(
            said.contains(&its_file.display().to_string()),
            "{bad}: {said}"
        );
        assert!(names_it, "{bad}: {said}");
    }
    // So it is where a glob passes the names on, and where the block lies in the module above.
    tmp.write("base/src/Bad/In.antt", &hidden[0]);
    let said = check("pub mod In\npub from base.Bad.In use *\n").expect_err("passed on");
    assert!(
        said.contains("cannot see whether module `base.Bad.In` ("),
        "{said}"
    );
    std::fs::remove_dir_all(tmp.root.join("base/src/Bad")).expect("removed");
    std::fs::remove_file(tmp.root.join("base/src/Bad.antt")).expect("removed");
    let nested = "pub mod Bad where\n  pub mod Sub where\n    pub data U : Type 0 where\n";
    tmp.write("base/src/Lib.antt", &format!("{nested}{unread}"));
    let said = check_single_file(&app).expect_err("a block in a block");
    assert!(
        said.contains("cannot see whether module `base` ("),
        "{said}"
    );
    tmp.write("base/src/Lib.antt", "pub mod Bad\n");
    // Nothing in these texts can have that name: it isn't there, or only as a part of longer names.
    let part = format!("-- Subset, aSub, Sub_1, Sub'\n{unread}");
    for bad in [unread, &part] {
        assert_eq!(check(bad), Ok(()), "{bad}");
    }
    // (it may stand there as a whole one, and a comment isn't told apart)
    for bad in ["-- Sub\n", "z = Bad.Sub\n", "z = 1Sub\n"] {
        check(&format!("{bad}{unread}")).expect_err(bad);
    }
}

/// The refusal says why the module does not parse. Of a module that is a symbolic link it quotes nothing: the link may lead to a key or a token.
#[cfg(unix)]
#[test]
fn mount_over_a_linked_module_that_does_not_parse_quotes_none_of_it() {
    let tmp = TempDir::new("broken-link");
    tmp.write(
        "base/antt-project.json",
        r#"{ "name": "base", "src": "src" }"#,
    );
    tmp.write("base/src/Lib.antt", "pub mod Bad\n");
    tmp.write(
        "dep/antt-project.json",
        r#"{ "name": "dep", "src": "src" }"#,
    );
    tmp.write("dep/src/Lib.antt", "pub data U : Type 0 where\n  u : U\n");
    tmp.write(
        "app/antt-project.json",
        r#"{ "name": "app", "src": "src", "mounts": { "base": "../base", "base.Bad.Sub": "../dep" } }"#,
    );
    tmp.write("app/src/Lib.antt", "pub mod App\n");
    let app = tmp.write(
        "app/src/App.antt",
        "from base.Bad.Sub use U, u\n\ny : U\ny = u\n",
    );
    let secret = tmp.write("secret", "not_a_secret\n-- Sub\n");
    std::os::unix::fs::symlink(secret, tmp.root.join("base/src/Bad.antt")).expect("a link");
    let said = check_single_file(&app).expect_err("the name is in the text");
    assert!(said.contains("cannot see"), "{said}");
    assert!(said.contains("symbolic link"), "{said}");
    assert!(!said.contains("not_a_secret"), "{said}");
}
