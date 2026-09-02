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

GenLicenseX cuenta con diferentes apartados para organizar las funciones principales:

### Inicio

Permite consultar rápidamente el estado del sistema y realizar las acciones principales relacionadas con la licencia.

### Herramientas

Incluye opciones adicionales de reparación, diagnóstico y administración.

### Acerca de

Información del proyecto, desarrollador y enlaces oficiales.

---

## Instalación

### Opción 1 — Descargar la última versión

Puedes descargar la versión más reciente desde:

[Descargar GenLicenseX](https://github.com/GensOsOfc/GenLicenseX/releases)

### Opción 2 — Clonar el repositorio

```bash
git clone https://github.com/GensOsOfc/GenLicenseX.git
