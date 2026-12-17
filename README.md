<p align="center">
  <img src="docs/banner.png" alt="GenLicenseX, administrador de licencias de Windows" width="100%">
</p>

<p align="center">
  <a href="https://github.com/GensOsOfc/GenLicenseX/releases/latest"><img src="https://img.shields.io/github/v/release/GensOsOfc/GenLicenseX?label=versi%C3%B3n&color=0078D4" alt="Versión"></a>
  <img src="https://img.shields.io/badge/PowerShell-5.1-0078D4?logo=powershell&logoColor=white" alt="PowerShell 5.1">
  <img src="https://img.shields.io/badge/Windows-7%20a%2011-0078D4?logo=windows&logoColor=white" alt="Windows 7 a 11">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licencia-MIT-0078D4" alt="Licencia MIT"></a>
</p>

<p align="center">
  <b>Consulta, instala y diagnostica la licencia de Windows desde una sola ventana, sin escribir comandos.</b><br>
  <a href="https://github.com/GensOsOfc/GenLicenseX/releases/latest">Descargar</a> ·
  <a href="https://www.youtube.com/@GeniousMods">Ver el video</a> ·
  <a href="https://ceneka.net/Genosdev">Apoyar el proyecto</a>
</p>

## Por qué lo hice

Hace un tiempo tenía esto como un script sencillo para trabajar con licencias de Windows: `slmgr /dli`, `slmgr /xpr`, revisar servicios, buscar la clave genérica de cada edición… Quise llevarlo un poco más allá y terminé rehaciéndolo con una interfaz, para tener todo junto y no depender de memorizar comandos.

GenLicenseX usa solo lo que ya trae Windows (`slmgr`, los servicios de licencias y el registro). No descarga nada; lo único que hace en red es comprobar si hay conexión con microsoft.com.

## Capturas

<p align="center">
  <img src="docs/screenshots/01-inicio.png" width="49%" alt="Inicio: estado de Windows y acciones">
  <img src="docs/screenshots/03-diagnostico.png" width="49%" alt="Diagnóstico de licenciamiento">
  <img src="docs/screenshots/02-instalar-clave.png" width="49%" alt="Instalar clave de producto">
  <img src="docs/screenshots/04-herramientas.png" width="49%" alt="Herramientas de mantenimiento">
</p>

## Qué puedes hacer

| | |
| --- | --- |
| **Ver el estado** | Edición, versión y compilación, canal de la licencia (Retail, OEM, Volume), tipo de activación, últimos 5 caracteres de la clave y servidor KMS configurado. |
| **Comprobar el sistema** | Revisa que estén bien Software Protection, License Manager y la conexión con los servidores de activación de Microsoft. |
| **Instalar una clave** | La clave genérica de instalación que corresponde a tu edición, o una clave propia. La clave completa no se guarda ni sale en los reportes. |
| **Reintentar la activación** | Vuelve a intentarlo con el mecanismo oficial de Windows. |
| **Diagnóstico** | Un resumen de la licencia y de los servicios que la manejan, con el problema explicado si encuentra uno. |
| **Reparación automática** | Limpia restos de configuración KMS, arranca los servicios de licencias si están detenidos y restaura la marca de agua del escritorio. No intenta activar Windows. |
| **Limpiar KMS** | Quita un servidor KMS que haya quedado configurado a mano. |
| **Exportar reporte** | Guarda un `.txt` con todo el diagnóstico para pedir ayuda, con la clave oculta. |

## Cómo se usa

1. Descarga el `.zip` de la [última versión](https://github.com/GensOsOfc/GenLicenseX/releases/latest) y extráelo.
2. Abre **`GenLicenseX.cmd`**.
3. Acepta el permiso de administrador. Lo necesita para leer y cambiar la licencia.
4. Espera unos segundos mientras consulta el equipo. En **Inicio** verás el estado; en **Más** están Diagnóstico, Herramientas y Reportes.

El video con todo el recorrido está en mi canal: [@GeniousMods](https://www.youtube.com/@GeniousMods).

> [!NOTE]
> Si aparece "Windows protegió tu PC", toca **Más información › Ejecutar de todas formas**. Pasa con cualquier script descargado de internet que no esté firmado.

## Antes de usarlo

> [!IMPORTANT]
> GenLicenseX **no activa Windows sin licencia**. No incluye métodos de activación no oficiales ni servidores KMS públicos.

Las claves genéricas de instalación son las que publica Microsoft para instalar o cambiar de edición. Sirven para eso, pero **no son una licencia**: para activar necesitas una licencia digital, una clave válida o el KMS de tu organización.

## Requisitos

- Windows 7, 8.1, 10 u 11, de 32 o 64 bits.
- Windows PowerShell 5.1. Ya viene en Windows 10 y 11; en Windows 7 y 8.1 se instala con [Windows Management Framework 5.1](https://www.microsoft.com/download/details.aspx?id=54616).
- Permisos de administrador.

## Archivos

| Archivo | Para qué es |
| --- | --- |
| `GenLicenseX.cmd` | El que abres. Inicia el script con los parámetros correctos. |
| `GenLicenseX.ps1` | La aplicación completa (interfaz y lógica) en un solo archivo. |
| `docs/` | Banner y capturas de este README. |

## Si algo falla

Abre un [issue](https://github.com/GensOsOfc/GenLicenseX/issues) con tu versión y edición de Windows, qué estabas haciendo y, si puedes, el reporte que exporta la app (**Herramientas › Exportar reporte**). No pegues claves completas.

## Apoya el proyecto

GenLicenseX es gratis. Si te sirvió y quieres que siga sacando versiones, puedes apoyarme en **[ceneka.net/Genosdev](https://ceneka.net/Genosdev)**. También ayuda mucho dejar una ⭐ aquí y compartirlo.

## Licencia

[MIT](LICENSE). Puedes usarlo, modificarlo y compartirlo.

---

Hecho por **GeniousMods | GnDev** · [YouTube](https://www.youtube.com/@GeniousMods) · [GitHub](https://github.com/GensOsOfc)

GenLicenseX es un proyecto independiente, sin relación con Microsoft.
