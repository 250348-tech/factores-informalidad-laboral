*===============================================================================
* PROYECTO: Factores determinantes de la informalidad laboral en la PEAO 
*           del departamento de Cusco, 2024
* SCRIPT:   02_analisis_entregable2_cusco.do
* AUTORES:    Arce Sencia Alvaro (250348)  y Almiron Ayma Luis Alberto (Código: 251145)  - UNSAAC / Facultad de Economía
* DOCENTE:  Olga Vargas Zapata
* INPUT:    datos_clean/enaho2024_cusco_peao_clean.dta
* OUTPUTS:  reportes/bitacora_entregable2.log
*           reportes/fig1_informalidad_educ_area.png
*           reportes/fig2_boxplot_edad_informal.png
*           reportes/fig3_lorenz_edad_formal_informal.png
*           reportes/fig4_prob_predicha_ciclo_vida.png
*           reportes/fig5_coeficientes_mlp.png
*===============================================================================

*-------------------------------------------------------------------------------
* 0. CONFIGURACIÓN DEL ENTORNO, RUTAS RELATIVAS Y BITÁCORA
*-------------------------------------------------------------------------------
version 16
clear all
set more off
macro drop _all
cd "C:\Users\60436\Documents\DATOS TEORIA\FACTORES DETERMINANTES DE LA INFORMALIDAD LABORAL"

* Ubicar automáticamente la carpeta raíz del proyecto si se ejecuta desde /scripts
capture confirm file "datos_clean/enaho2024_cusco_peao_clean.dta"
if _rc != 0 {
    capture confirm file "../datos_clean/enaho2024_cusco_peao_clean.dta"
    if _rc == 0 cd ".."
}

capture mkdir "reportes"

capture log close
log using "reportes/bitacora_entregable2.log", replace text

* Cargar base depurada del Entregable 1
use "datos_clean/enaho2024_cusco_peao_clean.dta", clear

* Reafirmar diseño muestral complejo oficial (INEI-ENAHO)
svyset conglome [pweight = fac500a], strata(estrato) singleunit(centered)

*-------------------------------------------------------------------------------
* 1. VARIABLES AUXILIARES PARA TABLERO DE INDICADORES Y GRÁFICOS
*-------------------------------------------------------------------------------

* Variable de informalidad en porcentaje (0 a 100) para reportes y gráficos
gen double informal_pct = informal * 100
label variable informal_pct "Tasa de informalidad laboral (%)"

* Categoría consolidada de nivel educativo (4 niveles excluyentes)
gen byte educ_cat = 1
replace educ_cat = 2 if educ_secundaria == 1
replace educ_cat = 3 if educ_sup_no_univ == 1
replace educ_cat = 4 if educ_sup_univ == 1

label define lbl_educ_cat 1 "Sin nivel / Primaria" ///
                          2 "Secundaria" ///
                          3 "Sup. no univ." ///
                          4 "Sup. universitaria"
label values educ_cat lbl_educ_cat
label variable educ_cat "Nivel educativo alcanzado"

* Grupos etarios del ciclo de vida laboral
gen byte grupo_edad = 1 if inrange(edad, 14, 29)
replace grupo_edad  = 2 if inrange(edad, 30, 59)
replace grupo_edad  = 3 if edad >= 60 & !missing(edad)

label define lbl_gedad 1 "Jóvenes (14-29)" ///
                       2 "Adultos (30-59)" ///
                       3 "Adultos mayores (60+)"
label values grupo_edad lbl_gedad
label variable grupo_edad "Grupo etario"

*-------------------------------------------------------------------------------
* 2. TABLERO DE INDICADORES ECONÓMICOS Y SOCIOECONÓMICOS PONDERADOS
*-------------------------------------------------------------------------------
display "======================================================================"
display "BLOQUE 1: TABLERO DE INDICADORES PONDERADOS (PEAO CUSCO, 2024)"
display "======================================================================"

* 2.1. Participación global y medidas de tendencia central ponderadas
svy: mean informal edad mujer educ_secundaria educ_sup_no_univ educ_sup_univ urbano casado
estat sd

* 2.2. Tasas ponderadas de informalidad por dominios sociodemográficos
svy: tabulate urbano informal, row se ci format(%9.4f)
svy: tabulate mujer informal, row se ci format(%9.4f)
svy: tabulate educ_cat informal, row se ci format(%9.4f)
svy: tabulate grupo_edad informal, row se ci format(%9.4f)
svy: tabulate casado informal, row se ci format(%9.4f)

* 2.3. Percentiles ponderados de la edad laboral (Total, Formal e Informal)
display "--- Percentiles ponderados de EDAD: Total PEAO Cusco ---"
summarize edad [aw = fac500a], detail

display "--- Percentiles ponderados de EDAD: Trabajadores Formales (0) ---"
summarize edad [aw = fac500a] if informal == 0, detail

display "--- Percentiles ponderados de EDAD: Trabajadores Informales (1) ---"
summarize edad [aw = fac500a] if informal == 1, detail

* 2.4. Cálculo nativo ponderado de Curva de Lorenz y Coeficiente de Gini (Edad)
*      (Mide desigualdad/concentración etaria en empleo formal vs. informal)
preserve
    * --- Submuestra Formal ---
    keep if informal == 0
    sort edad conglome vivienda hogar codperso
    gen double w = fac500a
    egen double W_tot = total(w)
    gen double cw = sum(w)
    gen double p_f = cw / W_tot
    gen double pbar_f = (cw - 0.5 * w) / W_tot
    gen double wy = w * edad
    egen double Y_tot = total(wy)
    gen double cy = sum(wy)
    gen double L_f = cy / Y_tot
    egen double num_g = total(wy * pbar_f)
    scalar gini_formal = (2 * num_g / Y_tot) - 1
    keep p_f L_f
    gen byte grupo = 0
    tempfile lorenz_f
    save `lorenz_f', replace
restore

preserve
    * --- Submuestra Informal ---
    keep if informal == 1
    sort edad conglome vivienda hogar codperso
    gen double w = fac500a
    egen double W_tot = total(w)
    gen double cw = sum(w)
    gen double p_i = cw / W_tot
    gen double pbar_i = (cw - 0.5 * w) / W_tot
    gen double wy = w * edad
    egen double Y_tot = total(wy)
    gen double cy = sum(wy)
    gen double L_i = cy / Y_tot
    egen double num_g = total(wy * pbar_i)
    scalar gini_informal = (2 * num_g / Y_tot) - 1
    keep p_i L_i
    gen byte grupo = 1
    tempfile lorenz_i
    save `lorenz_i', replace
restore

display "Coeficiente de Gini ponderado de edad (Sector Formal):   " %6.4f scalar(gini_formal)
display "Coeficiente de Gini ponderado de edad (Sector Informal): " %6.4f scalar(gini_informal)

*-------------------------------------------------------------------------------
* 3. MODELADO ESTADÍSTICO E INFERENCIA ECONOMÉTRICA
*-------------------------------------------------------------------------------
display "======================================================================"
display "BLOQUE 2: PRUEBAS DE HIPÓTESIS Y MODELO LINEAL DE PROBABILIDAD (MLP)"
display "======================================================================"

* 3.1. Pruebas de hipótesis de diferencia de proporciones (diseño muestral)
display "--- Test 1: Diferencia de informalidad Urbano vs. Rural ---"
svy: regress informal urbano

display "--- Test 2: Diferencia de informalidad Mujer vs. Hombre ---"
svy: regress informal mujer

display "--- Test 3: Diferencia de informalidad por Nivel Educativo (Base: Primaria/Sin nivel) ---"
svy: regress informal educ_secundaria educ_sup_no_univ educ_sup_univ

display "--- Test 4: Diferencia de informalidad Casado/Conviviente vs. Otro ---"
svy: regress informal casado

* 3.2. Prueba de hipótesis de diferencia de medias de edad (Informal vs. Formal)
display "--- Test 5: Diferencia de edad promedio (Informal vs. Formal) ---"
svy: regress edad informal

* 3.3. Estimación principal: Modelo Lineal de Probabilidad (MLP)
display "--- MODELO PRINCIPAL: Regresión Lineal Múltiple (MLP con diseño complejo) ---"
svy: regress informal edad edad2 mujer educ_secundaria educ_sup_no_univ ///
             educ_sup_univ urbano casado

* Punto de inflexión de la edad en el ciclo de vida laboral (-b1 / 2*b2)
nlcom (edad_inflexion: -_b[edad] / (2 * _b[edad2]))

* Semielasticidades (ey/dx: cambio porcentual en Pr(Informal) ante cambio unitario)
margins, eydx(edad mujer educ_secundaria educ_sup_no_univ educ_sup_univ urbano casado)

* Auditoría de predicciones dentro del intervalo unitario [0, 1]
predict double prob_mlp, xb
summarize prob_mlp, detail
count if prob_mlp < 0 | prob_mlp > 1

* 3.4. Contraste de robustez no lineal: Modelo Logit con diseño muestral
display "--- CONTRASTE DE ROBUSTEZ: Modelo Logit y Efectos Marginales Promedio ---"
svy: logit informal edad edad2 mujer educ_secundaria educ_sup_no_univ ///
           educ_sup_univ urbano casado
margins, dydx(edad mujer educ_secundaria educ_sup_no_univ educ_sup_univ urbano casado)

*-------------------------------------------------------------------------------
* 4. GALERÍA DE GRÁFICOS DE CALIDAD EDITORIAL (CAPA POR CAPA)
*-------------------------------------------------------------------------------

* --- FIGURA 1: Tasa de informalidad por nivel educativo y área de residencia ---
graph bar (mean) informal_pct [aw = fac500a], ///
    over(urbano, label(labsize(small))) ///
    over(educ_cat, label(labsize(small))) ///
    asyvars ///
    bar(1, color("217 95 2") lcolor("217 95 2")) ///
    bar(2, color("27 54 93") lcolor("27 54 93")) ///
    blabel(bar, format(%4.1f) size(vsmall) color(black)) ///
    ytitle("Tasa de informalidad laboral (%)", size(small)) ///
    ylabel(0(20)100, angle(horizontal) grid glcolor(gs14) labsize(small)) ///
    yscale(range(0 108)) ///
    legend(order(1 "Área Rural (Estratos 6-8)" 2 "Área Urbana (Estratos 1-5)") ///
           position(6) rows(1) size(small) region(lcolor(none))) ///
    title("Incidencia de la informalidad laboral por educación y área", ///
          size(medlarge) color(black)) ///
    subtitle("Población Económicamente Activa Ocupada (PEAO) de Cusco, 2024", ///
             size(small) color(gs6)) ///
    note("Fuente: INEI - ENAHO 2024 (datos ponderados con fac500a). Elaboración propia.", ///
         size(vsmall) color(gs6)) ///
    graphregion(color(white)) plotregion(color(white))

graph export "reportes/fig1_informalidad_educ_area.png", as(png) width(2400) replace

* --- FIGURA 2: Diagrama de cajas de edad según condición laboral y área ---
graph box edad [aw = fac500a], ///
    over(informal, label(labsize(small))) ///
    over(urbano, label(labsize(small))) ///
    asyvars ///
    box(1, color("27 54 93") lcolor("27 54 93")) ///
    box(2, color("217 95 2") lcolor("217 95 2")) ///
    marker(1, mcolor("27 54 93") msize(vsmall)) ///
    marker(2, mcolor("217 95 2") msize(vsmall)) ///
    ytitle("Edad en años cumplidos", size(small)) ///
    ylabel(15(15)95, angle(horizontal) grid glcolor(gs14) labsize(small)) ///
    legend(order(1 "Empleo Formal" 2 "Empleo Informal") ///
           position(6) rows(1) size(small) region(lcolor(none))) ///
    title("Distribución etaria de la PEAO formal e informal por área", ///
          size(medlarge) color(black)) ///
    subtitle("Mediana, rango intercuartílico y valores extremos ponderados (Cusco, 2024)", ///
             size(small) color(gs6)) ///
    note("Fuente: INEI - ENAHO 2024 (datos ponderados con fac500a). Elaboración propia.", ///
         size(vsmall) color(gs6)) ///
    graphregion(color(white)) plotregion(color(white))

graph export "reportes/fig2_boxplot_edad_informal.png", as(png) width(2400) replace

* --- FIGURA 3: Curva de Lorenz ponderada de la edad (Formal vs. Informal) ---
preserve
    use `lorenz_f', clear
    append using `lorenz_i'
    local gf : display %5.3f scalar(gini_formal)
    local gi : display %5.3f scalar(gini_informal)

    twoway (function y = x, range(0 1) lcolor(gs10) lpattern(dash) lwidth(medthin)) ///
           (line L_f p_f if grupo == 0, sort lcolor("27 54 93") lwidth(medthick)) ///
           (line L_i p_i if grupo == 1, sort lcolor("217 95 2") lwidth(medthick)), ///
           xtitle("Proporción acumulada de trabajadores ocupados", size(small)) ///
           ytitle("Proporción acumulada de años de edad", size(small)) ///
           xlabel(0(0.2)1, grid glcolor(gs14) labsize(small)) ///
           ylabel(0(0.2)1, angle(horizontal) grid glcolor(gs14) labsize(small)) ///
           aspectratio(1) ///
           legend(order(1 "Línea de equidistribución" ///
                        2 "Sector Formal (Gini = `gf')" ///
                        3 "Sector Informal (Gini = `gi')") ///
                  position(6) rows(2) size(small) region(lcolor(none))) ///
           title("Curva de Lorenz de concentración etaria por condición laboral", ///
                 size(medlarge) color(black)) ///
           subtitle("Comparación de dispersión generacional en la PEAO de Cusco, 2024", ///
                    size(small) color(gs6)) ///
           note("Fuente: INEI - ENAHO 2024 (ponderado con fac500a). Elaboración propia.", ///
                size(vsmall) color(gs6)) ///
           graphregion(color(white)) plotregion(color(white))

    graph export "reportes/fig3_lorenz_edad_formal_informal.png", as(png) width(2400) replace
restore

* --- FIGURA 4: Probabilidad predicha de informalidad a lo largo de la edad ---
quietly svy: regress informal c.edad##c.edad i.mujer i.educ_secundaria ///
                     i.educ_sup_no_univ i.educ_sup_univ i.urbano i.casado

quietly margins urbano, at(edad = (15(5)85))

marginsplot, ///
    recast(line) recastci(rarea) ///
    plot1opts(lcolor("217 95 2") lwidth(medthick)) ///
    ci1opts(color("217 95 2%20") lwidth(none)) ///
    plot2opts(lcolor("27 54 93") lwidth(medthick)) ///
    ci2opts(color("27 54 93%20") lwidth(none)) ///
    xtitle("Edad del trabajador (años cumplidos)", size(small)) ///
    ytitle("Probabilidad predicha de informalidad", size(small)) ///
    xlabel(15(10)85, grid glcolor(gs14) labsize(small)) ///
    ylabel(0.4(0.1)1.0, angle(horizontal) grid glcolor(gs14) labsize(small)) ///
    legend(order(3 "Área Rural" 4 "Área Urbana") ///
           position(6) rows(1) size(small) region(lcolor(none))) ///
    title("Trayectoria no lineal de la informalidad en el ciclo de vida", ///
          size(medlarge) color(black)) ///
    subtitle("Probabilidades predichas del MLP con IC al 95 % según área (Cusco, 2024)", ///
             size(small) color(gs6)) ///
    note("Fuente: INEI - ENAHO 2024 (estimación svy con controles sociodemográficos). Elaboración propia.", ///
         size(vsmall) color(gs6)) ///
    graphregion(color(white)) plotregion(color(white))

graph export "reportes/fig4_prob_predicha_ciclo_vida.png", as(png) width(2400) replace

* --- FIGURA 5: Efectos marginales del MLP (Intervalos de confianza al 95 %) ---
quietly svy: regress informal edad edad2 mujer educ_secundaria educ_sup_no_univ ///
                     educ_sup_univ urbano casado

preserve
    tempname memhold
    tempfile coef_data
    postfile `memhold' int id str35 etiqueta double b se ci_low ci_high using `coef_data', replace

    local df = e(df_r)
    local tcrit = invttail(`df', 0.025)

    local vars "mujer educ_secundaria educ_sup_no_univ educ_sup_univ urbano casado"
    local labs `""Mujer (vs. Hombre)" "Secundaria (vs. Primaria/Sin nivel)" "Sup. no univ. (vs. Primaria)" "Sup. univ. (vs. Primaria)" "Área Urbana (vs. Rural)" "Casado/Conviviente (vs. Otro)""'

    local k = 1
    foreach v of local vars {
        local lbl : word `k' of `labs'
        local est = _b[`v']
        local err = _se[`v']
        local low = `est' - `tcrit' * `err'
        local high = `est' + `tcrit' * `err'
        post `memhold' (`k') ("`lbl'") (`est') (`err') (`low') (`high')
        local ++k
    }
    postclose `memhold'

    use `coef_data', clear

    twoway (rcap ci_low ci_high id, horizontal lcolor("27 54 93") lwidth(medthick)) ///
           (scatter id b, mcolor("217 95 2") msymbol(circle) msize(medium)), ///
           xline(0, lcolor(gs8) lpattern(dash)) ///
           ylabel(1 "Mujer (vs. Hombre)" ///
                  2 "Secundaria (vs. Primaria)" ///
                  3 "Sup. no univ. (vs. Primaria)" ///
                  4 "Sup. univ. (vs. Primaria)" ///
                  5 "Área Urbana (vs. Rural)" ///
                  6 "Casado/Conviviente (vs. Otro)", ///
                  angle(horizontal) labsize(vsmall) grid glcolor(gs14)) ///
           yscale(reverse range(0.5 6.5)) ///
           xtitle("Cambio en probabilidad de informalidad (puntos porcentuales / 100)", size(small)) ///
           ytitle("") ///
           xlabel(-0.6(0.1)0.2, grid glcolor(gs14) labsize(small)) ///
           legend(order(2 "Coeficiente estimado (MLP)" 1 "Intervalo de confianza 95 %") ///
                  position(6) rows(1) size(small) region(lcolor(none))) ///
           title("Determinantes sociodemográficos de la informalidad en Cusco", ///
                 size(medium) color(black)) ///
           subtitle("Coeficientes del Modelo Lineal de Probabilidad con errores robustos (2024)", ///
                    size(small) color(gs6)) ///
           note("Fuente: INEI - ENAHO 2024 (svy: regress). Elaboración propia.", ///
                size(vsmall) color(gs6)) ///
           graphregion(color(white) margin(l+3 r+4)) plotregion(color(white))

    graph export "reportes/fig5_coeficientes_mlp.png", as(png) width(2400) replace
restore

display "======================================================================"
display "ENTREGA 2 FINALIZADA: Bitácora y 5 gráficos guardados en /reportes"
display "======================================================================"
log close