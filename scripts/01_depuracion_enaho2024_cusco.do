*===============================================================================
* PROYECTO: Factores determinantes de la informalidad laboral en la PEAO 
*           del departamento de Cusco, 2024
* SCRIPT:   01_depuracion_enaho2024_cusco.do
* AUTORES:    Arce Sencia Alvaro (250348)  y Almiron Ayma Luis Alberto (Código: 251145)  - UNSAAC / Facultad de Economía
* DOCENTE:  Olga Vargas Zapata
* FUENTE:   INEI - Encuesta Nacional de Hogares (ENAHO) 2024 (Anual Consolidada)
* OUTPUT:   datos_clean/enaho2024_cusco_peao_clean.dta
* BITÁCORA: reportes/bitacora_entregable1.log
*===============================================================================

*-------------------------------------------------------------------------------
* 0. CONFIGURACIÓN DEL ENTORNO Y BITÁCORA DE EJECUCIÓN
*-------------------------------------------------------------------------------
version 16
clear all
set more off
macro drop _all

* Ubicar automáticamente la carpeta raíz del proyecto si se ejecuta desde /scripts
capture confirm file "datos_raw/966-Modulo05 (1)/966-Modulo05/enaho01a-2024-500.dta"
if _rc != 0 {
    capture confirm file "../datos_raw/966-Modulo05 (1)/966-Modulo05/enaho01a-2024-500.dta"
    if _rc == 0 cd ".."
}

capture mkdir "datos_clean"
capture mkdir "reportes"

* Stata 14+ almacena las bases .dta y etiquetas nativamente en UTF-8
display "Codificación de consola: " c(charset) " | Formato .dta nativo: UTF-8"

capture log close
log using "reportes/bitacora_entregable1.log", replace text

*-------------------------------------------------------------------------------
* 1. IMPORTACIÓN NATIVA Y DEPURACIÓN INICIAL POR MÓDULO (ENAHO 2024 - .DTA)
*-------------------------------------------------------------------------------

* --- 1.1. Módulo 500: Empleo e Ingresos (Base Maestra) ---
local f500 "datos_raw/966-Modulo05 (1)/966-Modulo05/enaho01a-2024-500.dta"
capture confirm file "`f500'"
if _rc != 0 local f500 "datos_raw/enaho01a-2024-500.dta"

use "`f500'", clear
capture rename *, lower
keep conglome vivienda hogar codperso ubigeo estrato ocu500 fac500a ///
     p507 p510 p510a1 p510b p511a p558a1 p558a2 p558a3 p558a4
duplicates report conglome vivienda hogar codperso
duplicates drop conglome vivienda hogar codperso, force
tempfile mod500
save `mod500', replace

* --- 1.2. Módulo 200: Características de los Miembros del Hogar ---
local f200 "datos_raw/966-Modulo02 (1)/966-Modulo02/enaho01-2024-200.dta"
capture confirm file "`f200'"
if _rc != 0 local f200 "datos_raw/enaho01-2024-200.dta"

use "`f200'", clear
capture rename *, lower
keep conglome vivienda hogar codperso p204 p205 p206 p207 p208a p209
duplicates report conglome vivienda hogar codperso
duplicates drop conglome vivienda hogar codperso, force
tempfile mod200
save `mod200', replace

* --- 1.3. Módulo 300: Educación ---
local f300 "datos_raw/966-Modulo03 (1)/966-Modulo03/enaho01a-2024-300.dta"
capture confirm file "`f300'"
if _rc != 0 local f300 "datos_raw/enaho01a-2024-300.dta"

use "`f300'", clear
capture rename *, lower
keep conglome vivienda hogar codperso p301a
duplicates report conglome vivienda hogar codperso
duplicates drop conglome vivienda hogar codperso, force
tempfile mod300
save `mod300', replace

*-------------------------------------------------------------------------------
* 2. FUSIÓN HORIZONTAL DE MÓDULOS (MERGE 1:1)
*-------------------------------------------------------------------------------
use `mod500', clear

merge 1:1 conglome vivienda hogar codperso using `mod200'
tab _merge
keep if _merge == 3
drop _merge

merge 1:1 conglome vivienda hogar codperso using `mod300'
tab _merge
keep if _merge == 3
drop _merge

*-------------------------------------------------------------------------------
* 3. DELIMITACIÓN TERRITORIAL (CUSCO) Y POBLACIÓN OBJETIVO (PEAO 14+ AÑOS)
*-------------------------------------------------------------------------------
capture tostring ubigeo, replace format(%06.0f)
gen str2 dpto = substr(ubigeo, 1, 2)
keep if dpto == "08"

* Residentes habituales del hogar (Metodología oficial INEI-ENAHO)
keep if (p204 == 1 & p205 == 2) | (p204 == 2 & p206 == 1)

* Población en Edad de Trabajar (14 años a más) y Ocupada (PEAO: ocu500 == 1)
keep if ocu500 == 1
keep if p208a >= 14 & !missing(p208a)

*-------------------------------------------------------------------------------
* 4. CONSTRUCCIÓN DE INFORMALIDAD LABORAL (METODOLOGÍA INEI-OIT)
*-------------------------------------------------------------------------------
* Variable 10: Informalidad laboral (1 = Informal, 0 = Formal)
gen byte informal = .

* 4.1. Trabajador familiar no remunerado (p507 == 5) u otro (p507 == 7): Informal
replace informal = 1 if inlist(p507, 5, 7)

* 4.2. Empleador (1) o independiente (2): Formal si pertenece al sector público
*      o a unidad constituida/registrada en SUNAT con contabilidad formal
replace informal = 0 if inlist(p507, 1, 2) & ///
    (inlist(p510, 1, 2, 3) | p510a1 == 1 | (p510a1 == 2 & p510b == 1))
replace informal = 1 if inlist(p507, 1, 2) & missing(informal) & !missing(p507)

* 4.3. Asalariados (3 = Empleado, 4 = Obrero, 6 = Trabajador del hogar):
*      Formal si posee contrato laboral vigente y afiliación a pensiones
gen byte afil_pension = (p558a1 == 1 | p558a2 == 1 | p558a3 == 1 | p558a4 == 1)
replace informal = 0 if inlist(p507, 3, 4, 6) & inrange(p511a, 1, 6) & afil_pension == 1
replace informal = 1 if inlist(p507, 3, 4, 6) & missing(informal) & !missing(p507)

*-------------------------------------------------------------------------------
* 5. MANEJO DE VALORES PERDIDOS, ATÍPICOS Y VERIFICACIÓN DE LLAVES
*-------------------------------------------------------------------------------
misstable summarize informal p208a p207 p301a p209 estrato fac500a

* Recodificar código 99 ("No sabe / No responde") de educación como perdido (.)
replace p301a = . if p301a == 99

* Eliminar observaciones con datos incompletos en variables del modelo o factor nulo
drop if missing(informal, p208a, p207, p301a, p209, estrato, fac500a)
drop if fac500a <= 0

* Inspección de valores atípicos (outliers) en edad y factor de expansión
summarize p208a fac500a, detail

* Verificar que la edad se encuentre dentro del rango válido de la encuesta (14-98)
assert inrange(p208a, 14, 98)

* Verificación estricta de unicidad de registros por individuo
isid conglome vivienda hogar codperso

*-------------------------------------------------------------------------------
* 6. TRANSFORMACIONES Y CREACIÓN DE VARIABLES (DICCIONARIO DE DATOS)
*-------------------------------------------------------------------------------
* Variables 11 y 12: Edad en años cumplidos y edad al cuadrado
gen int edad   = p208a if !missing(p208a)
gen long edad2 = edad^2 if !missing(edad)

* Variable 13: Sexo (p207: 1 = Hombre, 2 = Mujer)
gen byte mujer = (p207 == 2) if !missing(p207)

* Variables 14, 15 y 16: Niveles educativos (Base omitida: Sin nivel / Primaria 1-4)
gen byte educ_secundaria  = inlist(p301a, 5, 6)     if !missing(p301a)
gen byte educ_sup_no_univ = inlist(p301a, 7, 8)     if !missing(p301a)
gen byte educ_sup_univ    = inlist(p301a, 9, 10, 11) if !missing(p301a)

* Variable 17: Área urbana (Metodología INEI: estratos 1 a 5 = Urbano, 6 a 8 = Rural)
gen byte urbano = (estrato <= 5) if !missing(estrato)

* Variable 18: Estado conyugal (p209: 1 = Conviviente, 2 = Casado/a)
gen byte casado = inlist(p209, 1, 2) if !missing(p209)

capture recast int estrato
capture recast byte ocu500

*-------------------------------------------------------------------------------
* 7. ETIQUETADO Y ESTRUCTURA FINAL DE LA BASE DEPURADA (18 VARIABLES)
*-------------------------------------------------------------------------------
keep  conglome vivienda hogar codperso ubigeo dpto estrato fac500a ocu500 ///
      informal edad edad2 mujer educ_secundaria educ_sup_no_univ educ_sup_univ ///
      urbano casado

order conglome vivienda hogar codperso ubigeo dpto estrato fac500a ocu500 ///
      informal edad edad2 mujer educ_secundaria educ_sup_no_univ educ_sup_univ ///
      urbano casado

label variable conglome         "Código de conglomerado (UPM)"
label variable vivienda         "Número de selección de vivienda (USM)"
label variable hogar            "Número secuencial del hogar"
label variable codperso         "Número de orden de la persona (UTM)"
label variable ubigeo           "Código de ubicación geográfica (6 dígitos)"
label variable dpto             "Código de departamento (08 = Cusco)"
label variable estrato          "Estrato muestral (1 a 8)"
label variable fac500a          "Factor de expansión poblacional de persona (Mód. 500)"
label variable ocu500           "Condición de actividad: Ocupado / PEAO (1 = Ocupado)"
label variable informal         "Condición de informalidad laboral (1 = Informal, 0 = Formal)"
label variable edad             "Edad en años cumplidos (14 a 98)"
label variable edad2            "Edad al cuadrado"
label variable mujer            "Sexo del trabajador (1 = Mujer, 0 = Hombre)"
label variable educ_secundaria  "Nivel educativo: Secundaria incompleta/completa (1 = Sí, 0 = Otro)"
label variable educ_sup_no_univ "Nivel educativo: Superior no universitaria (1 = Sí, 0 = Otro)"
label variable educ_sup_univ    "Nivel educativo: Superior universitaria/posgrado (1 = Sí, 0 = Otro)"
label variable urbano           "Área de residencia (1 = Urbano [estratos 1-5], 0 = Rural [6-8])"
label variable casado           "Estado conyugal (1 = Casado o conviviente, 0 = Otro)"

label define lbl_informal 0 "Formal" 1 "Informal"
label values informal lbl_informal

label define lbl_mujer 0 "Hombre" 1 "Mujer"
label values mujer lbl_mujer

label define lbl_urbano 0 "Rural" 1 "Urbano"
label values urbano lbl_urbano

label define lbl_casado 0 "Otro estado" 1 "Casado o conviviente"
label values casado lbl_casado

label define lbl_sino 0 "Otro / No" 1 "Sí"
label values ocu500 educ_secundaria educ_sup_no_univ educ_sup_univ lbl_sino

*-------------------------------------------------------------------------------
* 8. DECLARACIÓN DEL DISEÑO MUESTRAL COMPLEJO (SVYSET) Y VALIDACIÓN
*-------------------------------------------------------------------------------
svyset conglome [pweight = fac500a], strata(estrato) singleunit(centered)

svydescribe
svy: tabulate informal, count cell format(%12.2f)

*-------------------------------------------------------------------------------
* 9. EXPORTACIÓN DE BASE DEPURADA Y CIERRE DE BITÁCORA
*-------------------------------------------------------------------------------
compress
label data "ENAHO 2024 - PEAO Departamento de Cusco Depurada (18 variables)"
save "datos_clean/enaho2024_cusco_peao_clean.dta", replace

describe
summarize informal edad edad2 mujer educ_secundaria educ_sup_no_univ ///
          educ_sup_univ urbano casado fac500a

display "Proceso finalizado exitosamente. Base guardada en datos_clean/enaho2024_cusco_peao_clean.dta"
log close