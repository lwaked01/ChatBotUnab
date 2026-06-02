# Asistente Académico CCD-UNAB

Chatbot conversacional para el Centro de Competencias Digitales de la UNAB. Un estudiante escribe su número de identificación y pregunta por su avance, sus notas o la oferta de cursos, y el asistente responde consultando la base de datos en tiempo real. También responde preguntas sobre el reglamento, porque tiene indexada la normativa del centro.

Está construido sobre n8n (versión 2.x) con tres flujos de trabajo separados, una base PostgreSQL en Supabase y los modelos de OpenAI para el razonamiento y los embeddings.

## Qué hace

El asistente entiende dos tipos de preguntas y decide solo cuál herramienta usar:

- **Datos del estudiante.** "¿Cómo voy en mis pilares?", "¿cuáles son mis notas?", "¿qué cursos puedo inscribir?". Para esto traduce la pregunta a SQL y consulta las tablas académicas.
- **Normativa.** "¿Cuántas veces puedo repetir una materia reprobada?", "¿qué necesito para certificarme?". Para esto busca en el reglamento que se cargó previamente como documento.

La conversación tiene memoria, así que una vez que el estudiante da su ID no tiene que repetirlo en cada pregunta.

## Arquitectura

El proyecto se divide en tres workflows porque cada uno tiene una responsabilidad distinta y un ciclo de vida distinto. El de setup se corre una vez. El de indexación se corre cada vez que hay normativa nueva. El del chatbot queda activo de forma permanente.

```
                   ┌─────────────────────────┐
                   │   Supabase (PostgreSQL)  │
                   │                          │
   datos del CCD ──►  estudiante, notas,      │
                   │  oferta, progreso...     │
                   │                          │
   pgvector ───────►  documentos_vector       │
                   └───────────┬──────────────┘
                               │
        ┌──────────────────────┼───────────────────────┐
        │                      │                        │
 ┌──────▼──────┐      ┌────────▼────────┐      ┌────────▼────────┐
 │  1. Setup   │      │  2. RAG /       │      │  3. Chatbot     │
 │  pgvector   │      │  Indexación     │      │                 │
 │             │      │                 │      │  Chat Trigger   │
 │  crea tabla │      │  sube PDF/TXT,  │      │  + AI Agent     │
 │  y función  │      │  trocea, calcula│      │  + 2 tools      │
 │  de búsqueda│      │  vectores       │      │  (SQL + vector) │
 └─────────────┘      └─────────────────┘      └─────────────────┘
```

### Workflow 1: Setup de pgvector

Prepara la base para guardar vectores. Activa la extensión `vector`, crea la tabla `documentos_vector` y la función `match_documentos_vector` que hace la comparación por similitud. Se ejecuta una sola vez. El SQL equivalente está en `sql/01_setup_pgvector.sql` por si prefieres correrlo directo.

### Workflow 2: Indexación (RAG)

Recibe un documento por un formulario web, lo parte en fragmentos, calcula el embedding de cada fragmento con `text-embedding-3-small` y los guarda en `documentos_vector`. Cada vez que el centro publique un reglamento nuevo, se sube por aquí.

### Workflow 3: Chatbot

Es el que ve el usuario final. El nodo Chat Trigger genera una página de chat pública (estilo ChatGPT). Detrás hay un AI Agent con dos herramientas conectadas: una consulta SQL contra las tablas académicas y una búsqueda vectorial contra la normativa. El agente lee la pregunta y elige cuál usar.

## Modelo de datos

Las tablas vienen del diseño original del curso. Los nombres importan porque el agente los tiene escritos en sus instrucciones.

| Tabla / Vista | Para qué sirve |
|---|---|
| `estudiante` | Datos básicos: id, nombre, programa, año de ingreso |
| `catalogo_materias_ccd` | Catálogo de materias, su pilar y su plan |
| `cursos_estudiantes` | Qué materias ha matriculado cada estudiante |
| `registro_notas` | Notas: `A` aprobado, `R` reprobado |
| `oferta` | Cursos disponibles y sus fechas de matrícula |
| `progreso_academico` (vista) | Estado de cada pilar por estudiante, ya calculado |
| `documentos_vector` | Fragmentos de normativa con su vector |

Dos reglas de negocio que conviene tener presentes:

- El plan se deriva del año de ingreso. Desde 2025 es `nuevo`, antes es `antiguo`.
- La ruta formativa tiene tres pilares: Competencias Digitales Básicas, Analítica y Contenido Digital, y Transformación Digital. La vista `progreso_academico` ya indica cuáles están cumplidos.

## Puesta en marcha

Necesitas una instancia de n8n (2.x o superior), un proyecto de Supabase con las tablas académicas ya cargadas, y una API key de OpenAI.

**1. Importa los tres workflows.** En n8n, usa importar desde archivo con cada JSON de la carpeta `workflows/`.

**2. Crea las credenciales.** Los JSON traen los IDs de credencial como `REEMPLAZAR_ID_CRED`, así que al importar n8n te pedirá asignarlas. Crea dos:

- Una credencial **Postgres** con los datos de conexión de Supabase (host del pooler, puerto 5432, base `postgres`, tu usuario y contraseña, SSL en `Allow`).
- Una credencial **OpenAI** con tu API key.

Asígnalas a todos los nodos que las pidan.

**3. Corre el setup.** Abre el Workflow 1, asígnale la credencial Postgres al nodo y ejecútalo una vez. Crea la tabla de vectores y la función de búsqueda. Para verificar, esta consulta debe devolver una fila con la función:

```sql
SELECT n.nspname, p.proname
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE p.proname = 'match_documentos_vector';
```

**4. Indexa la normativa.** Activa el Workflow 2, abre la URL de su formulario y sube el reglamento en PDF o TXT. Para comprobar que se guardó:

```sql
SELECT COUNT(*) FROM documentos_vector;          -- debe ser mayor que 0
SELECT vector_dims(embedding) FROM documentos_vector LIMIT 1;  -- debe dar 1536
```

**5. Activa el chatbot.** Abre el Workflow 3, confirma que tiene las credenciales y actívalo. La URL del chat aparece en el nodo Chat Trigger. Esa es la que se comparte con los estudiantes.

## Detalles que cuestan una tarde si no se saben

Documento aquí las cosas que rompieron durante el montaje, porque ninguna daba error visible y todas costaron tiempo de encontrar.

**Los nombres de columna del vector tienen que coincidir entre indexación y búsqueda.** El nodo que inserta guardó el texto en una columna llamada `content`, pero el nodo que busca, si lo dejas con sus opciones por defecto, busca en una columna `text`. Resultado: la búsqueda devuelve vacío sin quejarse. Ambos nodos PGVector deben tener el mismo `Content Column Name` en sus opciones. Este fue el último error y el más difícil de ver.

**El embedding de indexación y el de búsqueda deben ser el mismo modelo.** Si indexas con `text-embedding-3-small` y buscas con otro, los vectores no son comparables y no encuentra nada. Aquí ambos usan `text-embedding-3-small`, que produce vectores de 1536 dimensiones. Si lo cambias, cambia también la dimensión en el SQL del setup.

**"Verde" en n8n no significa que funcionó.** Significa que el nodo terminó sin lanzar una excepción. Un nodo puede procesar un archivo vacío, insertar cero filas y quedar en verde. La única prueba real de que algo se guardó es ir a la base y contar las filas.

**El nodo de vectores puede crear la tabla por su cuenta.** Si el nombre de tabla del nodo no coincide con la que creaste en el setup, el nodo crea una nueva tabla con el nombre que tenga configurado y guarda ahí. Terminas con datos en una tabla y buscando en otra. Vale la pena confirmar que todos los nodos apuntan a `documentos_vector`.

## Pendientes y mejoras

Algunas cosas quedaron funcionando pero no en su forma ideal:

- **El chatbot usa un usuario Postgres con permisos de administrador.** Debería usar un usuario de solo lectura, para que ninguna consulta generada por el modelo pueda modificar datos. Es un cambio recomendado antes de cualquier uso real.
- **Las tablas no tienen Row Level Security activado.** Para un ejercicio académico no es crítico, pero expone los datos de los estudiantes a quien tenga la clave.
- El reglamento indexado durante las pruebas es ficticio. Antes de usar el asistente de verdad hay que vaciar `documentos_vector` y cargar la normativa real.

## Stack

n8n 2.x, PostgreSQL (Supabase) con pgvector, OpenAI (`gpt-4o-mini` para el chat, `text-embedding-3-small` para los embeddings).
