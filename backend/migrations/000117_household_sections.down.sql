ALTER TABLE chores DROP COLUMN IF EXISTS section_id;
ALTER TABLE lists DROP COLUMN IF EXISTS section_id;
DROP TABLE IF EXISTS household_section_members;
DROP TABLE IF EXISTS household_sections;
