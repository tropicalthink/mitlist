-- Sections (plans/064): named parts of a big household, a floor or a
-- kitchen. A member may be in several; nothing is private. A list (and, with
-- the chores work, a chore) may belong to one; deleting the section makes it
-- the whole household's again. Members are read through active memberships,
-- so someone who leaves drops out by themselves.
CREATE TABLE household_sections (
    id UUID PRIMARY KEY,
    group_id UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 60),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX idx_household_sections_name ON household_sections (group_id, lower(name));

CREATE TABLE household_section_members (
    section_id UUID NOT NULL REFERENCES household_sections(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    PRIMARY KEY (section_id, user_id)
);

ALTER TABLE lists ADD COLUMN section_id UUID REFERENCES household_sections(id) ON DELETE SET NULL;
ALTER TABLE chores ADD COLUMN section_id UUID REFERENCES household_sections(id) ON DELETE SET NULL;

CREATE INDEX idx_lists_section ON lists (section_id) WHERE section_id IS NOT NULL;
CREATE INDEX idx_chores_section ON chores (section_id) WHERE section_id IS NOT NULL;
