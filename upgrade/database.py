"""Fills a database of the version before, or compares it with the one the new version migrated."""
import hashlib
import sqlite3
import sys

OLD_VERSION, NEW_VERSION = 35, 36
SEEDED = 3000


def fill(path):
    db = sqlite3.connect(path)
    assert db.execute("PRAGMA user_version").fetchone()[0] == OLD_VERSION
    saved = db.execute("SELECT id, folder_id, content, user_id FROM saved_tweet").fetchall()
    print("Saved through the app:", [(row[0], row[1]) for row in saved])
    assert sorted(row[1] is None for row in saved) == [False, True], "one post in a folder and one unfiled expected"
    folder, content, user = next((row[1], row[2], row[3]) for row in saved if row[1])
    db.execute("INSERT INTO saved_tweet_folder (id, name, position, created_at) "
               "VALUES ('second', 'Second', 1, '2026-01-01T00:00:00.000')")
    folders = [folder, "second", None, "deleted"]
    db.executemany(
        "INSERT INTO saved_tweet (id, content, user_id, folder_id, saved_at) VALUES (?, ?, ?, ?, ?)",
        [(f"seed{i}", content, user if i % 5 else None, folders[i % 4],
          f"2026-01-{i % 28 + 1:02} 10:00:{i % 60:02}") for i in range(SEEDED)])
    db.execute("INSERT INTO saved_tweet (id, content, folder_id, saved_at) VALUES ('big', ?, 'second', '2025-01-01 00:00:00')",
               (content[:-1] + ',"padding":"' + "x" * 1_000_000 + '"}',))
    db.commit()
    db.execute("PRAGMA wal_checkpoint(TRUNCATE)")
    db.close()


def posts(path, folders_query):
    db = sqlite3.connect(path)
    assert db.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
    folders = {}
    for tweet, folder in db.execute(folders_query):
        folders.setdefault(tweet, set()).add(folder)
    rows = db.execute("SELECT id, content, user_id, saved_at FROM saved_tweet")
    return (db.execute("PRAGMA user_version").fetchone()[0],
            {id: (hashlib.sha256(content.encode()).hexdigest(), user, saved_at, frozenset(folders.get(id, ())))
             for id, content, user, saved_at in rows},
            db.execute("SELECT * FROM saved_tweet_folder ORDER BY id").fetchall(),
            [row[1] for row in db.execute("PRAGMA table_info(saved_tweet)")],
            sorted(row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type = 'table'")))


def compare(before, after):
    old = posts(before, "SELECT id, folder_id FROM saved_tweet WHERE folder_id IS NOT NULL")
    new = posts(after, "SELECT tweet_id, folder_id FROM saved_tweet_folder_member")
    print("Versions:", old[0], "->", new[0])
    print("Posts:", len(old[1]), "->", len(new[1]))
    print("Posts in a folder:", sum(bool(p[3]) for p in old[1].values()), "->", sum(bool(p[3]) for p in new[1].values()))
    print("Columns:", new[3])
    changed = [id for id in old[1].keys() | new[1].keys() if old[1].get(id) != new[1].get(id)]
    print("Posts lost or changed:", len(changed), changed[:5])
    assert (old[0], new[0]) == (OLD_VERSION, NEW_VERSION)
    assert len(old[1]) == SEEDED + 3
    assert not changed
    assert old[2] == new[2], "the folders changed"
    assert "folder_id" not in new[3] and "saved_tweet_old" not in new[4]
    print("The upgrade kept every post, date, author and folder")


{"fill": fill, "compare": compare}[sys.argv[1]](*sys.argv[2:])
