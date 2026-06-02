-- ============================================================
-- Preparación de la base vectorial para el RAG del CCD-UNAB
-- Ejecutar una sola vez sobre la base Postgres de Supabase.
-- Requiere un usuario con permiso para CREATE EXTENSION.
-- ============================================================

-- 1) Extensión pgvector
CREATE EXTENSION IF NOT EXISTS vector;

-- 2) Tabla donde el workflow RAG inserta los fragmentos de normativa.
--    El nodo PGVector de n8n la crea sola al primer insert, pero dejarla
--    declarada aquí documenta su estructura real (1536 dims = text-embedding-3-small).
CREATE TABLE IF NOT EXISTS documentos_vector (
    id        BIGSERIAL PRIMARY KEY,
    content   TEXT,
    metadata  JSONB,
    embedding VECTOR(1536)
);

-- 3) Función de búsqueda por similitud.
--    El nodo de búsqueda del chatbot la invoca para comparar el vector
--    de la pregunta contra los vectores guardados.
CREATE OR REPLACE FUNCTION match_documentos_vector (
    query_embedding VECTOR(1536),
    match_count INT DEFAULT 5,
    filter JSONB DEFAULT '{}'
) RETURNS TABLE (
    id BIGINT,
    content TEXT,
    metadata JSONB,
    similarity FLOAT
)
LANGUAGE plpgsql AS $$
BEGIN
  RETURN QUERY
  SELECT
    documentos_vector.id,
    documentos_vector.content,
    documentos_vector.metadata,
    1 - (documentos_vector.embedding <=> query_embedding) AS similarity
  FROM documentos_vector
  WHERE documentos_vector.metadata @> filter
  ORDER BY documentos_vector.embedding <=> query_embedding
  LIMIT match_count;
END;
$$;

-- Verificación rápida (opcional)
-- SELECT COUNT(*) FROM documentos_vector;
-- SELECT vector_dims(embedding) FROM documentos_vector LIMIT 1;  -- debe dar 1536
