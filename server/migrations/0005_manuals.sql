-- Migration number: 0005    manual books database
CREATE TABLE manuals (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    item_id INTEGER REFERENCES items(id) ON DELETE SET NULL,
    title TEXT NOT NULL,
    brand TEXT,
    model_number TEXT,
    summary TEXT,
    language TEXT NOT NULL DEFAULT 'en',
    source_language TEXT,
    markdown_content TEXT NOT NULL DEFAULT '',
    raw_ocr_text TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE manual_pages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    manual_id INTEGER NOT NULL REFERENCES manuals(id) ON DELETE CASCADE,
    r2_key TEXT NOT NULL UNIQUE,
    content_type TEXT NOT NULL,
    size INTEGER NOT NULL,
    sort_order INTEGER NOT NULL DEFAULT 0,
    ocr_text TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX idx_manuals_item ON manuals(item_id);
CREATE INDEX idx_manuals_title ON manuals(title);
CREATE INDEX idx_manuals_updated ON manuals(updated_at);
CREATE INDEX idx_manual_pages_manual ON manual_pages(manual_id);
