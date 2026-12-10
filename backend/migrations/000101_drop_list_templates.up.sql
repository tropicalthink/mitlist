-- D-24: list templates are removed. Nothing in the app created them, and the
-- /templates routes are gone. Chore templates (chore_templates) stay.
DROP TABLE IF EXISTS template_items;
DROP TABLE IF EXISTS templates;
