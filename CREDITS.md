# Créditos y licencia

Defeat-Hazard es software libre bajo la **GNU General Public License v3.0 o posterior** (archivo
[`LICENSE`](LICENSE)). Es una versión modificada de trabajos anteriores con la misma licencia; la GPL
pide conservar esta licencia y reconocer su origen, y este archivo es ese reconocimiento.

## Proyectos de los que parte

- **foxhound** (readmet3xt-lab): la capa de compatibilidad original.
- **VIctory** y su fork **VIctory-NVIDIA** (trustno1-coder): la base sobre la que se construyó
  Defeat-Hazard v2 y v3.

## Trabajo de otros incorporado

Partes del código vienen de forks y parches publicados bajo GPL-3.0:

- **Belobug / beloooo** (VIctory-Belobug-AMD): estimación de luz ambiente, registros de los heaps de
  descriptores, subidas de texturas, piezas del pool de memoria y de la cola de envíos.
- **DexNom** (fork de VIctory): salida nativa a 1440p, FidelityFX en el host, varias correcciones del
  traductor de shaders y de memoria.
- **fxceless** (victory-fork) y **lichenlang89**: colocación de hilos en núcleos rápidos, envío de listas
  en un hilo propio y otras ideas de rendimiento.
- **skornuta** (victory-memory-stack): la pila de memoria (devolución de slots, recorte de asignadores,
  presupuestos empaquetados).
- **Steenax6** (VIctory-NVID): partes de la cola de envíos.
- **rorodev6** (victory-nvidia-megafork): `BVH_MISS` y `NAN_SCRUB`.
- **ItsMK1** (VIctory-MnK-patches): ratón y teclado.
- **Marvisak, desplmfao, avatarmanz, TaynanGT**: correcciones y mediciones citadas en el historial.
- **Whiplash-NVIDIA** (equipo Whiplash; a su vez de gear-cgbj y LukeFarch): el índice y las pipelines precompiladas
  (`precompiled.rs`, método 0x218) y los programas nativos guardados sin envoltorio.

## Lo propio de Defeat-Hazard

Hazard (HazardCharlyX): el renombrado y la reorganización de la v3, los renderer ports 1 y 5 para NVIDIA,
el análisis de LDS heredado como último recurso en tarjetas de 32 lanes, la carrera de las caras negras,
el lanzador y el menú F1 de Defeat-Hazard, y las mediciones en RTX 3080 y RTX 5070.

## Lo que no es de nadie de aquí

Este repositorio **no contiene** archivos, código ni recursos de ningún juego ni de ningún kit de
desarrollo: cada persona usa su propia copia del juego.
