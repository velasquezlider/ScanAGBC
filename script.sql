-- Requiere la extension pgcrypto para usar crypt/gen_salt.
CREATE EXTENSION IF NOT EXISTS pgcrypto;

INSERT INTO users (email, password_hash, created_at)
VALUES (
  'admin@correos.bo',
  crypt('admin123', gen_salt('bf', 12)),
  CURRENT_TIMESTAMP
)
ON CONFLICT (email) DO UPDATE
SET
  password_hash = EXCLUDED.password_hash,
  created_at = EXCLUDED.created_at;
