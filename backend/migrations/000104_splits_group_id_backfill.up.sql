-- Fills splits.group_id (000097) for the splits written before its trigger,
-- 5,000 rows a transaction in primary key order, so no lock is held for
-- longer than one batch. One statement: the pgx migration driver sends a
-- file in one batch, and a DO block may only commit when it is the whole
-- batch. Run again, it skips every row already filled.
DO $$
DECLARE
    lo uuid := '00000000-0000-0000-0000-000000000000';
    hi uuid;
BEGIN
    LOOP
        SELECT id INTO hi FROM splits WHERE id > lo ORDER BY id OFFSET 4999 LIMIT 1;
        IF hi IS NULL THEN
            UPDATE splits s SET group_id = e.group_id
              FROM expenses e
             WHERE e.id = s.expense_id AND s.group_id IS NULL AND s.id > lo;
            COMMIT;
            EXIT;
        END IF;
        UPDATE splits s SET group_id = e.group_id
          FROM expenses e
         WHERE e.id = s.expense_id AND s.group_id IS NULL AND s.id > lo AND s.id <= hi;
        COMMIT;
        lo := hi;
    END LOOP;
END
$$;
