# Hebra y Obsidian

**Hebra** encaja si quieres leer y editar Markdown en tu Mac y que tus agentes consulten los mismos archivos, incluso con la app cerrada. **Obsidian** encaja si tu trabajo gira en torno a la edición visual y los complementos.

[Instalar Hebra y conectar tu agente](README.md#instalación)

## Qué cambia en el trabajo diario

| Necesidad | Hebra | Obsidian |
| --- | --- | --- |
| Preguntar desde la terminal | La CLI lee el disco directamente y ordena por relevancia BM25. | La [CLI de escritorio](https://obsidian.md/help/cli) se comunica con la app y la inicia si está cerrada. |
| Recibir contexto | Dos textos de hasta 4.000 caracteres cada uno y hasta cuatro títulos con sus rutas. Las notas archivadas se identifican. | La búsqueda puede devolver rutas o líneas de contexto. El agente puede pedir los archivos que le interesen. |
| Retomar un proyecto | `hebra --project <slug>` muestra la ficha, los títulos activos y decisiones pendientes de confirmación. | Puedes combinar búsquedas, etiquetas y propiedades de tu bóveda. |
| Editar a mano | En Mac, un clic en el texto o `⌘E` abre el Markdown original en la misma columna. Guarda con `⌘S` o cancela. | [Vista previa en vivo y modo fuente](https://obsidian.md/help/edit-and-read). |
| Navegar | Carpetas reales, etiquetas, proyectos, estados, enlaces internos y enlaces entrantes. | Enlaces, etiquetas, [grafo](https://obsidian.md/help/plugins/graph) y [complementos](https://obsidian.md/help/community-plugins). |
| Configurar el agente | Una guía breve por sesión. La tarea determina qué consultar. | Cada integración elige sus instrucciones, su búsqueda y el contexto que carga. |

Hebra reconoce enlaces `[[nota]]` y propiedades sencillas de la cabecera. Los complementos de Obsidian, sus consultas dinámicas y sus vistas especiales no se ejecutan en Hebra. Un Markdown suelto se puede abrir en Hebra sin incorporarlo a la memoria.

## Benchmark de búsqueda local

Medimos el trabajo de un agente que busca información desde la terminal en un Mac con chip M4 Pro. Cada herramienta recibió una copia idéntica de 743 archivos Markdown. Usamos Hebra con BM25 y Obsidian 1.16.2 con los complementos integrados y `search:context`. Cada comando podía devolver hasta seis notas distintas.

Antes de buscar, identificamos qué notas y qué datos respondían a cada una de las 30 preguntas. En la primera serie usamos las consultas originales. En la segunda reformulamos 21 con palabras clave y mantuvimos las otras nueve. Las dos herramientas recibieron los mismos términos en cada serie.

### ¿Apareció la nota correcta?

Contamos cada pregunta una sola vez si apareció alguna de las notas esperadas dentro del límite indicado. Una ruta entre los seis resultados puede ayudar al agente a localizar un archivo aunque todavía tenga que abrirlo.

| Posición de la primera nota esperada | Hebra | Obsidian CLI |
| --- | ---: | ---: |
| Consulta original, entre las seis primeras | 21/30 | 11/30 |
| Palabras clave, en primer lugar | 24/30 | 8/30 |
| Palabras clave, entre las dos primeras | 25/30 | 11/30 |
| Palabras clave, entre las seis primeras | **28/30** | **11/30** |

| Tipo de búsqueda con palabras clave | Hebra, primeras seis | Obsidian CLI, primeras seis |
| --- | ---: | ---: |
| Términos exactos | 8/8 | 8/8 |
| Términos ambiguos | 6/7 | 3/7 |
| Conceptos | 8/9 | 0/9 |
| Relaciones entre notas | 6/6 | 0/6 |

Hebra ordena por relevancia y puede encontrar una nota que solo contenga parte de los términos. En Obsidian pasamos los términos juntos, sin añadir operadores de búsqueda. La categoría «Relaciones entre notas» describe las preguntas. Hebra las resolvió mediante búsqueda de texto.

### ¿Qué datos recibió el agente?

Hebra devuelve hasta dos textos de 4.000 caracteres cada uno y hasta cuatro títulos con sus rutas. Obsidian devuelve líneas coincidentes. Comprobamos la presencia de los datos esperados mediante patrones de texto definidos para cada nota.

| Salida de la búsqueda con palabras clave | Hebra | Obsidian CLI |
| --- | ---: | ---: |
| Contiene al menos un dato esperado | 25/30 | 9/30 |
| Contiene todos los datos esperados | 19/30 | 8/30 |
| Contiene al menos un dato esperado en los 11 aciertos compartidos | 11/11 | 9/11 |

La última fila incluye solo las 11 consultas en las que ambas herramientas encontraron una nota esperada. La presencia de un dato por sí sola no garantiza una respuesta correcta ni vigente.

### Tiempo, CPU y memoria

Con ambas interfaces abiertas, hicimos una consulta de calentamiento por herramienta. Después intercalamos los comandos en orden aleatorio, con 30 consultas originales y 30 por palabras clave para cada herramienta.

| Medida en 60 ejecuciones por herramienta | Hebra | Obsidian CLI |
| --- | ---: | ---: |
| Tiempo mediano hasta que terminó el comando | 13,3 ms | 216,5 ms |
| Percentil 95 del tiempo | 35,8 ms | 583,7 ms |
| CPU acumulada por consulta, mediana | 36,8 ms | 242,9 ms |
| Pico de memoria física del comando | 3,0 MiB | 28,4 MiB |

El tiempo incluye el arranque del comando y la recogida de su salida. La CPU suma el trabajo de los núcleos, por lo que puede superar el tiempo transcurrido. En Obsidian incluye también el trabajo de la app que atiende la consulta. Hebra lee los archivos desde la propia CLI. La memoria mide únicamente el proceso que ejecuta cada comando. Para medir el consumo de las apps abiertas o la respuesta al teclear haría falta otra prueba.

### Comprobaciones adicionales

- Hebra omite `_index.md` en la raíz y buscó en 742 notas. Al excluir ese archivo también en Obsidian se mantuvieron los 11 aciertos con palabras clave. El tiempo mediano de las 60 consultas fue de 214,4 ms.
- También probamos a unir los términos con `OR` en Obsidian, manteniendo la exclusión de `_index.md`. En esa variante apareció una nota esperada entre las seis primeras en 8 de las 30 búsquedas por palabras clave.
- Volvimos a ejecutar las 60 consultas con la CLI actual de Hebra. En todos los casos coincidieron la posición del primer acierto y los datos detectados. La mediana fue de 13,9 ms. La tabla conserva los tiempos de la prueba conjunta.

La colección y las preguntas son privadas. Las cifras describen esta muestra y esta configuración. Pueden variar según el equipo, los complementos, la carga y la forma de preguntar.

## Cómo compararlos con tus notas

1. Prepara dos copias de los mismos Markdown. Abre una de ellas en Obsidian con su CLI habilitada. Usa la otra como `HEBRA_HOME`.
2. Escribe las preguntas, las palabras clave y las rutas que considerarías correctas antes de medir. Anota también los datos que tendría que recuperar el agente.
3. Prueba una consulta de calentamiento. Después alterna los dos comandos para cada consulta, con tus propias rutas y el nombre de la bóveda de prueba.

   ```sh
   consulta="autenticación sesión login"
   HEBRA_HOME="$HOME/PruebaHebra" hebra "$consulta"
   obsidian vault="PruebaObsidian" search:context query="$consulta" limit=6
   ```

4. Anota el puesto de la primera ruta esperada y los datos presentes en la salida. Mide cuánto tarda cada comando en terminar. Para el percentil 95, ordena los tiempos de menor a mayor y toma el valor en el puesto 57 de 60.
5. Si también comparas las respuestas de la IA, usa sesiones nuevas del mismo modelo y comprueba cada respuesta en las fuentes.

Si quieres probar Hebra primero como lector, abre un Markdown con `⌘O`. Para dar memoria a un agente, sigue la [guía de instalación](README.md#instalación).
