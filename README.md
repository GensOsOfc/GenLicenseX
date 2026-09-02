# GenLicenseX

<p align="center">
  <b>Gestor de licencias de Windows desarrollado en PowerShell.</b>
</p>

<p align="center">
  Consulta, administra y diagnostica el estado de activación de Windows desde una interfaz sencilla.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/PowerShell-5.1-blue?logo=powershell" alt="PowerShell">
  <img src="https://img.shields.io/badge/Windows-7%2B-blue?logo=windows" alt="Windows">
  <img src="https://img.shields.io/github/v/release/GensOsOfc/GenLicenseX?label=versi%C3%B3n" alt="Release">
  <img src="https://img.shields.io/github/stars/GensOsOfc/GenLicenseX?style=flat" alt="Stars">
</p>

---

## Sobre GenLicenseX

**GenLicenseX** es una herramienta que he estado desarrollando para facilitar la gestión y el diagnóstico de licencias de Windows.

La idea es tener varias funciones relacionadas con la activación de Windows reunidas en una sola interfaz, sin tener que estar ejecutando comandos manualmente cada vez.

Está desarrollada principalmente en **PowerShell**, junto con un archivo `.cmd` para iniciar la herramienta de una forma más sencilla.

---

## Funciones

- Consultar el estado actual de activación de Windows.
- Ver información de la edición y arquitectura del sistema.
- Instalar claves genéricas de Windows.
- Instalar manualmente una clave de producto.
- Reintentar la activación.
- Herramientas de diagnóstico.
- Reparación automática de algunos problemas relacionados con la activación.
- Gestión de configuraciones KMS.
- Exportación de reportes de diagnóstico.
- Protección de información sensible en los reportes.
- Interfaz gráfica sencilla para utilizar todas las funciones.

---

## Interfaz

GenLicenseX cuenta con diferentes apartados para organizar las funciones principales.

### Inicio

Permite consultar rápidamente el estado del sistema y realizar las acciones principales relacionadas con la licencia.

### Herramientas

Incluye opciones adicionales de reparación, diagnóstico y administración.

### Acerca de

Información del proyecto, desarrollador y enlaces oficiales.

---

## Captura

<p align="center">
  <img src="assets/GenLicenseX.png" width="900" alt="Interfaz de GenLicenseX">
</p>

---

## Instalación

### Opción 1 — Descargar la última versión

Puedes descargar la versión más reciente desde:

[Descargar GenLicenseX](https://github.com/GensOsOfc/GenLicenseX/releases)

### Opción 2 — Clonar el repositorio

```bash
git clone https://github.com/GensOsOfc/GenLicenseX.git
```

Después entra en la carpeta del proyecto y ejecuta el archivo `.cmd`.

---

## Cómo usarlo

1. Descarga o clona el repositorio.
2. Extrae los archivos si descargaste un `.zip`.
3. Ejecuta el archivo `.cmd`.
4. Acepta los permisos de administrador cuando Windows los solicite.
5. GenLicenseX abrirá automáticamente su interfaz.
6. Selecciona la opción que necesites.

> Algunas funciones necesitan permisos de administrador para trabajar correctamente con el sistema de licencias de Windows.

---

## Importante

GenLicenseX **no está diseñado para realizar bypass de HWID ni utilizar servidores KMS públicos o no autorizados**.

Las funciones de la herramienta están enfocadas en administrar, consultar y diagnosticar los mecanismos de licenciamiento disponibles en Windows.

Para activar Windows de manera permanente debes contar con una licencia válida cuando esta sea requerida.

Las claves genéricas incluidas por Microsoft permiten instalar o cambiar determinadas ediciones de Windows, pero **no representan por sí solas una licencia digital válida**.

---

## Compatibilidad

GenLicenseX está pensado para funcionar en sistemas Windows, incluyendo:

- Windows 7
- Windows 8 / 8.1
- Windows 10
- Windows 11

Algunas funciones pueden variar dependiendo de la versión y edición de Windows utilizada.

---

## Requisitos

- Windows
- PowerShell
- Permisos de administrador
- Arquitectura x64 o x86 compatible

---

## Video

Puedes ver la presentación y funcionamiento de GenLicenseX en mi canal:

[GeniousMods en YouTube](https://www.youtube.com/@GeniousMods)

---

## Proyecto

Repositorio oficial:

[github.com/GensOsOfc/GenLicenseX](https://github.com/GensOsOfc/GenLicenseX)

Perfil / organización:

[github.com/GensOsOfc](https://github.com/GensOsOfc)

---

## Reportar errores

Si encuentras algún problema utilizando GenLicenseX, puedes reportarlo desde:

[Issues de GenLicenseX](https://github.com/GensOsOfc/GenLicenseX/issues)

Cuando reportes un error, intenta incluir:

- Versión de Windows.
- Edición de Windows.
- Versión de GenLicenseX.
- Descripción del problema.
- Captura o reporte de diagnóstico si es necesario.

Evita publicar claves de producto completas u otra información sensible.

---

## Próximas mejoras

GenLicenseX todavía está en desarrollo.

Tengo pensado seguir mejorando la interfaz, agregar nuevas herramientas de diagnóstico y corregir cualquier problema que vaya apareciendo.

Si tienes alguna idea que pueda mejorar el proyecto, puedes dejarla en los Issues del repositorio.

---

## Autor

Desarrollado por **GeniousMods | GnDev**

GitHub: [GensOsOfc](https://github.com/GensOsOfc)

YouTube: [GeniousMods](https://www.youtube.com/@GeniousMods)


---

## Apoya el proyecto

Si GenLicenseX te sirve:

- Dale una ⭐ al repositorio.
- Comparte el proyecto.
- Reporta errores.
- Déjame tus ideas para próximas versiones.

Eso ayuda bastante a seguir mejorándolo.

---

<p align="center">
  <b>GenLicenseX</b><br>
  Hecho con PowerShell.
</p>
