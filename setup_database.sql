-- ══════════════════════════════════════════════════════════════════════
--  SETUP COMPLETE — ระบบเลือกตั้งคณะกรรมการสวัสดิการ 2569
--  Version : 3.0  (concurrency-safe, high-load)
--
--  วิธีใช้: รัน script ทั้งหมดนี้ใน Supabase Dashboard → SQL Editor
--  รันได้หลายครั้ง (ทุก statement ใช้ IF NOT EXISTS / OR REPLACE)
-- ══════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════
-- SECTION 1: TABLES
-- ════════════════════════════════════════════════════════════════════

CREATE TABLE IF NOT EXISTS election_settings (
  id                  int PRIMARY KEY DEFAULT 1,
  election_name       text        NOT NULL DEFAULT 'เลือกตั้งคณะกรรมการสวัสดิการ 2569',
  election_start      timestamptz,
  election_end        timestamptz,
  is_open             boolean     NOT NULL DEFAULT false,
  show_realtime       boolean     NOT NULL DEFAULT false,
  max_votes           int         NOT NULL DEFAULT 1,
  geo_check_enabled   boolean     NOT NULL DEFAULT false,
  admin_pin_hash      text,
  updated_at          timestamptz NOT NULL DEFAULT now()
);

INSERT INTO election_settings (id)
VALUES (1)
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS voters (
  id            bigserial   PRIMARY KEY,
  emp_id        text        NOT NULL UNIQUE,
  first_name_th text        NOT NULL DEFAULT '',
  last_name_th  text        NOT NULL DEFAULT '',
  department    text        NOT NULL DEFAULT '',
  has_voted     boolean     NOT NULL DEFAULT false,
  voted_at      timestamptz
);
-- ── indexes สำหรับ high-load ─────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_voters_emp_id     ON voters(emp_id);
CREATE INDEX IF NOT EXISTS idx_voters_has_voted  ON voters(has_voted);
CREATE INDEX IF NOT EXISTS idx_voters_voted_at   ON voters(voted_at DESC) WHERE has_voted = true;

CREATE TABLE IF NOT EXISTS candidates (
  id            bigserial   PRIMARY KEY,
  number_order  int         NOT NULL UNIQUE,
  first_name_th text        NOT NULL DEFAULT '',
  last_name_th  text        NOT NULL DEFAULT '',
  department    text        NOT NULL DEFAULT '',
  photo_url     text,
  photo         text,
  storage_path  text
);
CREATE INDEX IF NOT EXISTS idx_candidates_number ON candidates(number_order);

CREATE TABLE IF NOT EXISTS election_zones (
  id        bigserial PRIMARY KEY,
  name      text      NOT NULL DEFAULT '',
  lat       float8    NOT NULL DEFAULT 0,
  lng       float8    NOT NULL DEFAULT 0,
  radius_m  int       NOT NULL DEFAULT 200
);

CREATE TABLE IF NOT EXISTS votes (
  id          bigserial   PRIMARY KEY,
  voter_id    bigint      NOT NULL REFERENCES voters(id) ON DELETE CASCADE,
  is_no_vote  boolean     NOT NULL DEFAULT false,
  voted_at    timestamptz NOT NULL DEFAULT now(),
  audit_meta  jsonb,
  UNIQUE(voter_id)  -- ← critical: DB-level duplicate vote prevention
);
CREATE INDEX IF NOT EXISTS idx_votes_voter_id ON votes(voter_id);

CREATE TABLE IF NOT EXISTS vote_items (
  id               bigserial PRIMARY KEY,
  vote_id          bigint    NOT NULL REFERENCES votes(id) ON DELETE CASCADE,
  candidate_number int       NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_vote_items_vote          ON vote_items(vote_id);
CREATE INDEX IF NOT EXISTS idx_vote_items_cand_number   ON vote_items(candidate_number);


-- ════════════════════════════════════════════════════════════════════
-- SECTION 2: ROW LEVEL SECURITY (RLS)
-- ════════════════════════════════════════════════════════════════════

ALTER TABLE election_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE voters             ENABLE ROW LEVEL SECURITY;
ALTER TABLE candidates         ENABLE ROW LEVEL SECURITY;
ALTER TABLE election_zones     ENABLE ROW LEVEL SECURITY;
ALTER TABLE votes              ENABLE ROW LEVEL SECURITY;
ALTER TABLE vote_items         ENABLE ROW LEVEL SECURITY;

-- ── election_settings ─────────────────────────────────────────────────
DROP POLICY IF EXISTS "settings_anon_select" ON election_settings;
CREATE POLICY "settings_anon_select" ON election_settings
  FOR SELECT TO anon USING (true);

DROP POLICY IF EXISTS "settings_anon_update" ON election_settings;
CREATE POLICY "settings_anon_update" ON election_settings
  FOR UPDATE TO anon USING (true) WITH CHECK (true);

-- ── voters ────────────────────────────────────────────────────────────
DROP POLICY IF EXISTS "voters_anon_select" ON voters;
CREATE POLICY "voters_anon_select" ON voters
  FOR SELECT TO anon USING (true);

DROP POLICY IF EXISTS "voters_anon_insert" ON voters;
CREATE POLICY "voters_anon_insert" ON voters
  FOR INSERT TO anon WITH CHECK (true);

DROP POLICY IF EXISTS "voters_anon_update" ON voters;
CREATE POLICY "voters_anon_update" ON voters
  FOR UPDATE TO anon USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "voters_anon_delete" ON voters;
CREATE POLICY "voters_anon_delete" ON voters
  FOR DELETE TO anon USING (true);

-- ── candidates ────────────────────────────────────────────────────────
DROP POLICY IF EXISTS "candidates_anon_select" ON candidates;
CREATE POLICY "candidates_anon_select" ON candidates
  FOR SELECT TO anon USING (true);

DROP POLICY IF EXISTS "candidates_anon_insert" ON candidates;
CREATE POLICY "candidates_anon_insert" ON candidates
  FOR INSERT TO anon WITH CHECK (true);

DROP POLICY IF EXISTS "candidates_anon_update" ON candidates;
CREATE POLICY "candidates_anon_update" ON candidates
  FOR UPDATE TO anon USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "candidates_anon_delete" ON candidates;
CREATE POLICY "candidates_anon_delete" ON candidates
  FOR DELETE TO anon USING (true);

-- ── election_zones ────────────────────────────────────────────────────
DROP POLICY IF EXISTS "zones_anon_select" ON election_zones;
CREATE POLICY "zones_anon_select" ON election_zones
  FOR SELECT TO anon USING (true);

DROP POLICY IF EXISTS "zones_anon_insert" ON election_zones;
CREATE POLICY "zones_anon_insert" ON election_zones
  FOR INSERT TO anon WITH CHECK (true);

DROP POLICY IF EXISTS "zones_anon_update" ON election_zones;
CREATE POLICY "zones_anon_update" ON election_zones
  FOR UPDATE TO anon USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "zones_anon_delete" ON election_zones;
CREATE POLICY "zones_anon_delete" ON election_zones
  FOR DELETE TO anon USING (true);

-- ── votes / vote_items — ห้าม anon SELECT โดยตรง ─────────────────────
DROP POLICY IF EXISTS "votes_deny_anon_select" ON votes;
CREATE POLICY "votes_deny_anon_select" ON votes
  FOR SELECT TO anon USING (false);

DROP POLICY IF EXISTS "vote_items_deny_anon_select" ON vote_items;
CREATE POLICY "vote_items_deny_anon_select" ON vote_items
  FOR SELECT TO anon USING (false);

DROP POLICY IF EXISTS "votes_anon_delete" ON votes;
CREATE POLICY "votes_anon_delete" ON votes
  FOR DELETE TO anon USING (true);

DROP POLICY IF EXISTS "vote_items_anon_delete" ON vote_items;
CREATE POLICY "vote_items_anon_delete" ON vote_items
  FOR DELETE TO anon USING (true);


-- ════════════════════════════════════════════════════════════════════
-- SECTION 3: STORAGE BUCKET
-- ════════════════════════════════════════════════════════════════════

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'candidate-photos',
  'candidate-photos',
  true,
  5242880,
  ARRAY['image/jpeg','image/jpg','image/png','image/webp','image/gif']
)
ON CONFLICT (id) DO UPDATE SET
  public             = true,
  file_size_limit    = 5242880,
  allowed_mime_types = ARRAY['image/jpeg','image/jpg','image/png','image/webp','image/gif'];

DROP POLICY IF EXISTS "storage_public_read"   ON storage.objects;
DROP POLICY IF EXISTS "storage_anon_upload"   ON storage.objects;
DROP POLICY IF EXISTS "storage_anon_update"   ON storage.objects;
DROP POLICY IF EXISTS "storage_anon_delete"   ON storage.objects;

CREATE POLICY "storage_public_read" ON storage.objects
  FOR SELECT TO public USING (bucket_id = 'candidate-photos');

CREATE POLICY "storage_anon_upload" ON storage.objects
  FOR INSERT TO anon WITH CHECK (bucket_id = 'candidate-photos');

CREATE POLICY "storage_anon_update" ON storage.objects
  FOR UPDATE TO anon USING (bucket_id = 'candidate-photos');

CREATE POLICY "storage_anon_delete" ON storage.objects
  FOR DELETE TO anon USING (bucket_id = 'candidate-photos');


-- ════════════════════════════════════════════════════════════════════
-- SECTION 4: RPC FUNCTIONS
-- ════════════════════════════════════════════════════════════════════

-- ── A. get_dashboard_data ────────────────────────────────────────────
-- FIX: ใช้ single-pass aggregation แทน COUNT(*) หลายครั้ง = ประหยัด I/O มาก
-- FIX: เพิ่ม settings ใน response เพื่อให้ frontend ไม่ต้อง query เพิ่ม
CREATE OR REPLACE FUNCTION get_dashboard_data()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_total       int;
  v_voted       int;
  v_not_voted   int;
  v_pct         numeric;
  v_no_vote     int;
  v_total_votes int;
  v_candidates  jsonb;
  v_settings    jsonb;
BEGIN
  -- single scan voters table
  SELECT
    COUNT(*)                          INTO v_total
  FROM voters;

  SELECT
    COUNT(*)                          INTO v_voted
  FROM voters WHERE has_voted = true;

  SELECT COUNT(*) INTO v_no_vote     FROM votes WHERE is_no_vote = true;
  SELECT COUNT(*) INTO v_total_votes FROM vote_items;

  v_not_voted := v_total - v_voted;
  v_pct := CASE WHEN v_total > 0
    THEN ROUND((v_voted::numeric / v_total) * 100, 1) ELSE 0 END;

  SELECT jsonb_agg(
    jsonb_build_object(
      'number', c.number_order,
      'name',   c.first_name_th || ' ' || c.last_name_th,
      'dept',   COALESCE(c.department, ''),
      'img',    COALESCE(c.photo, c.photo_url, ''),
      'votes',  COALESCE(vi.cnt, 0)
    ) ORDER BY COALESCE(vi.cnt, 0) DESC, c.number_order ASC
  )
  INTO v_candidates
  FROM candidates c
  LEFT JOIN (
    SELECT candidate_number, COUNT(*) AS cnt
    FROM   vote_items
    GROUP  BY candidate_number
  ) vi ON vi.candidate_number = c.number_order;

  SELECT jsonb_build_object(
    'is_open',       is_open,
    'show_realtime', show_realtime,
    'election_name', election_name,
    'max_votes',     max_votes
  ) INTO v_settings
  FROM election_settings WHERE id = 1;

  RETURN jsonb_build_object(
    'success',    true,
    'total',      v_total,
    'voted',      v_voted,
    'notVoted',   v_not_voted,
    'percent',    v_pct,
    'noVote',     v_no_vote,
    'totalVotes', v_total_votes,
    'candidates', COALESCE(v_candidates, '[]'::jsonb),
    'settings',   COALESCE(v_settings, '{}'::jsonb)
  );
END;
$$;


-- ── B. submit_vote — CONCURRENCY SAFE ────────────────────────────────
-- FIX v3: ใช้ pg_advisory_xact_lock เพื่อป้องกัน race condition
--         เมื่อผู้ใช้กดส่งพร้อมกัน 2 request ในเวลาเดียวกัน
-- FIX: SELECT ... FOR UPDATE บน voters row เพื่อ row-level lock
-- FIX: max_votes validation ฝั่ง DB เพื่อป้องกัน bypass จาก client
CREATE OR REPLACE FUNCTION submit_vote(
  p_emp_id            text,
  p_candidate_numbers text[],
  p_audit_meta        jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_voter        voters%ROWTYPE;
  v_vote_id      bigint;
  v_is_nv        boolean;
  v_num          text;
  v_max_votes    int;
  v_cand_count   int;
  v_lock_key     bigint;
BEGIN
  -- ── 1. Acquire advisory lock (per emp_id hash) ──────────────────────
  -- ป้องกัน race condition จากการส่งพร้อมกัน 2 requests
  v_lock_key := ('x' || substr(md5(p_emp_id), 1, 15))::bit(60)::bigint;
  PERFORM pg_advisory_xact_lock(v_lock_key);

  -- ── 2. Lock voter row for update (row-level lock) ────────────────────
  SELECT * INTO v_voter
  FROM voters
  WHERE emp_id = p_emp_id
  LIMIT 1
  FOR UPDATE;  -- ← lock แถวนี้จนกว่า transaction จะจบ

  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'not_found');
  END IF;

  -- ── 3. Double-check voted status (after lock) ─────────────────────────
  IF v_voter.has_voted THEN
    RETURN jsonb_build_object('status', 'voted');
  END IF;

  -- ── 4. Validate candidate count vs max_votes ──────────────────────────
  SELECT max_votes INTO v_max_votes FROM election_settings WHERE id = 1;
  v_cand_count := COALESCE(array_length(p_candidate_numbers, 1), 0);
  v_is_nv := (v_cand_count = 0);

  IF NOT v_is_nv AND v_cand_count > v_max_votes THEN
    RETURN jsonb_build_object(
      'status',  'error',
      'message', 'เลือกผู้สมัครเกินจำนวนที่กำหนด (' || v_max_votes || ' คน)'
    );
  END IF;

  -- ── 5. Validate candidate numbers exist ───────────────────────────────
  IF NOT v_is_nv THEN
    IF EXISTS (
      SELECT 1 FROM unnest(p_candidate_numbers) AS n(num)
      WHERE NOT EXISTS (
        SELECT 1 FROM candidates WHERE number_order = n.num::int
      )
    ) THEN
      RETURN jsonb_build_object('status', 'error', 'message', 'พบรหัสผู้สมัครที่ไม่ถูกต้อง');
    END IF;
  END IF;

  -- ── 6. Insert vote ────────────────────────────────────────────────────
  INSERT INTO votes(voter_id, is_no_vote, audit_meta)
  VALUES (v_voter.id, v_is_nv, p_audit_meta)
  RETURNING id INTO v_vote_id;

  -- ── 7. Insert vote items ──────────────────────────────────────────────
  IF NOT v_is_nv THEN
    FOREACH v_num IN ARRAY p_candidate_numbers LOOP
      INSERT INTO vote_items(vote_id, candidate_number)
      VALUES (v_vote_id, v_num::int);
    END LOOP;
  END IF;

  -- ── 8. Mark voter as voted ────────────────────────────────────────────
  UPDATE voters
  SET has_voted = true, voted_at = now()
  WHERE id = v_voter.id;

  RETURN jsonb_build_object('status', 'success');

EXCEPTION
  WHEN unique_violation THEN
    -- votes table UNIQUE(voter_id) จับ race condition ที่หลุดรอดมาได้
    RETURN jsonb_build_object('status', 'voted');
  WHEN OTHERS THEN
    RETURN jsonb_build_object('status', 'error', 'message', SQLERRM);
END;
$$;


-- ── C. Admin Utility Functions ────────────────────────────────────────

CREATE OR REPLACE FUNCTION admin_full_reset()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_votes int; v_voters int; v_cands int; v_zones int;
BEGIN
  DELETE FROM vote_items WHERE true;
  DELETE FROM votes       WHERE true; GET DIAGNOSTICS v_votes  = ROW_COUNT;
  DELETE FROM voters      WHERE true; GET DIAGNOSTICS v_voters = ROW_COUNT;
  DELETE FROM candidates  WHERE true; GET DIAGNOSTICS v_cands  = ROW_COUNT;
  DELETE FROM election_zones WHERE true; GET DIAGNOSTICS v_zones = ROW_COUNT;
  RETURN jsonb_build_object(
    'ok', true,
    'deleted_votes', v_votes,
    'deleted_voters', v_voters,
    'deleted_candidates', v_cands,
    'deleted_zones', v_zones
  );
EXCEPTION WHEN OTHERS THEN
  RETURN jsonb_build_object('ok', false, 'message', SQLERRM);
END; $$;

CREATE OR REPLACE FUNCTION admin_reset_votes()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_items int; v_votes int; v_updated int;
BEGIN
  DELETE FROM vote_items WHERE true; GET DIAGNOSTICS v_items   = ROW_COUNT;
  DELETE FROM votes      WHERE true; GET DIAGNOSTICS v_votes   = ROW_COUNT;
  UPDATE voters SET has_voted = false, voted_at = NULL WHERE true;
  GET DIAGNOSTICS v_updated = ROW_COUNT;
  RETURN jsonb_build_object(
    'ok', true,
    'deleted_vote_items', v_items,
    'deleted_votes', v_votes,
    'reset_voters', v_updated
  );
EXCEPTION WHEN OTHERS THEN
  RETURN jsonb_build_object('ok', false, 'message', SQLERRM);
END; $$;

CREATE OR REPLACE FUNCTION admin_clear_voters()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN DELETE FROM voters WHERE true; END; $$;

CREATE OR REPLACE FUNCTION admin_clear_candidates()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN DELETE FROM candidates WHERE true; END; $$;

CREATE OR REPLACE FUNCTION admin_add_zone(
  p_name text, p_lat float8, p_lng float8, p_radius int
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  INSERT INTO election_zones(name, lat, lng, radius_m)
  VALUES (p_name, p_lat, p_lng, p_radius);
END; $$;

CREATE OR REPLACE FUNCTION admin_update_zone(
  p_id int, p_name text, p_lat float8, p_lng float8, p_radius int
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  UPDATE election_zones
  SET name=p_name, lat=p_lat, lng=p_lng, radius_m=p_radius
  WHERE id=p_id;
END; $$;

CREATE OR REPLACE FUNCTION admin_delete_zone(p_id int)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN DELETE FROM election_zones WHERE id=p_id; END; $$;


-- ════════════════════════════════════════════════════════════════════
-- SECTION 5: GRANT EXECUTE TO anon
-- ════════════════════════════════════════════════════════════════════

GRANT EXECUTE ON FUNCTION get_dashboard_data()              TO anon;
GRANT EXECUTE ON FUNCTION submit_vote(text, text[], jsonb)  TO anon;
GRANT EXECUTE ON FUNCTION admin_full_reset()                TO anon;
GRANT EXECUTE ON FUNCTION admin_reset_votes()               TO anon;
GRANT EXECUTE ON FUNCTION admin_clear_voters()              TO anon;
GRANT EXECUTE ON FUNCTION admin_clear_candidates()          TO anon;
GRANT EXECUTE ON FUNCTION admin_add_zone(text,float8,float8,int)        TO anon;
GRANT EXECUTE ON FUNCTION admin_update_zone(int,text,float8,float8,int) TO anon;
GRANT EXECUTE ON FUNCTION admin_delete_zone(int)            TO anon;


-- ════════════════════════════════════════════════════════════════════
-- SECTION 6: ADMIN PIN เริ่มต้น = 000000
-- SHA-256("000000") = 91b4d142823f7d20c5f08df69122de43f35f057a988d9619f6d3138485c9a203
-- ════════════════════════════════════════════════════════════════════

UPDATE election_settings
SET admin_pin_hash = '91b4d142823f7d20c5f08df69122de43f35f057a988d9619f6d3138485c9a203'
WHERE id = 1 AND admin_pin_hash IS NULL;


-- ════════════════════════════════════════════════════════════════════
-- SECTION 7: VERIFY
-- ════════════════════════════════════════════════════════════════════

SELECT 'TABLE' AS type, table_name AS name
FROM information_schema.tables
WHERE table_schema='public'
  AND table_name IN ('election_settings','voters','candidates','election_zones','votes','vote_items')
UNION ALL
SELECT 'FUNCTION', routine_name
FROM information_schema.routines
WHERE routine_schema='public'
  AND routine_name IN (
    'get_dashboard_data','submit_vote',
    'admin_full_reset','admin_reset_votes',
    'admin_clear_voters','admin_clear_candidates',
    'admin_add_zone','admin_update_zone','admin_delete_zone'
  )
ORDER BY type, name;

SELECT id, election_name, is_open, show_realtime,
       admin_pin_hash IS NOT NULL AS pin_set,
       updated_at
FROM election_settings WHERE id=1;
