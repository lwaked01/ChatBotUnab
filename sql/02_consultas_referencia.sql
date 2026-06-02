-- ============================================================
-- Consultas de referencia del CCD-UNAB
-- Adaptadas desde el cuaderno original del profesor a los nombres
-- reales de la base en Supabase.
--
-- Equivalencias frente al cuaderno:
--   registro_nota        -> registro_notas
--   progreso_estudiante  -> progreso_academico
--   cursos_faltantes     -> cursos_reprobados (concepto distinto)
--   plan 'Nuevo'/'Antiguo' -> 'nuevo'/'antiguo' (minúsculas)
-- ============================================================

-- Progreso de un estudiante (consulta central del chatbot)
SELECT * FROM progreso_academico WHERE id_estudiante = '20220003';

-- Notas detalladas con su pilar
SELECT rn.fecha_registro, rn.codigo_materia, cm.nombre_materia, cm.pilar, rn.nota
FROM registro_notas rn
LEFT JOIN catalogo_materias_ccd cm ON cm.codigo_materia = rn.codigo_materia
WHERE rn.id_estudiante = '20220003'
ORDER BY rn.fecha_registro;

-- Oferta vigente (inscripción abierta hoy)
SELECT nombre_curso, pilar, modalidad, cupos_disponibles, fecha_fin_matricula, docente
FROM oferta
WHERE activo = TRUE
  AND (fecha_fin_matricula IS NULL OR fecha_fin_matricula >= CURRENT_DATE)
ORDER BY fecha_inicio_matricula NULLS LAST;

-- Estadísticas de cumplimiento por plan
SELECT
    plan,
    COUNT(*) AS total,
    COUNT(*) FILTER (WHERE pilar1_cumplido) AS p1_cumplido,
    COUNT(*) FILTER (WHERE pilar2_cumplido) AS p2_cumplido,
    COUNT(*) FILTER (WHERE pilar3_cumplido) AS p3_cumplido,
    COUNT(*) FILTER (WHERE pilar1_cumplido AND pilar2_cumplido AND pilar3_cumplido) AS ruta_completa
FROM progreso_academico
GROUP BY plan
ORDER BY plan;
