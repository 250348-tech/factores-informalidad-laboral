*===============================================================================
* PROYECTO: Análisis y Pronóstico de la Tasa de Empleo Informal en el Perú
* Autor: Arce Sencia Alvaro (Código: 250348)
* Autor: Almiron Ayma Luis Alberto (Código: 251145)
* SCRIPT: 03_series_tiempo_pronostico.do
* FUENTE: INEI - Informe Técnico "Comportamiento de los indicadores del
*         mercado laboral a Nivel Nacional y en 27 Ciudades" (2T 2025, Ago. 2025)
*===============================================================================

clear
macro drop _all
set more off
capture log close

capture mkdir "datos_clean"
capture mkdir "resultados_informalidad"
log using "resultados_informalidad/03_log_pronostico.log", replace text

*-------------------------------------------------------------------------------
* 1. INGRESO DE DATOS OFICIALES (CUADRO N° 08 - INEI EPEN 2022-2025)
*-------------------------------------------------------------------------------
input str6 period_str double inf_nacional
"2022q4" 73.7
"2023q1" 73.1
"2023q2" 72.6
"2023q3" 72.1
"2023q4" 71.7
"2024q1" 71.4
"2024q2" 71.1
"2024q3" 71.0
"2024q4" 70.9
"2025q1" 70.8
"2025q2" 70.7
end

gen trimestre = quarterly(period_str, "YQ")
format trimestre %tq
tsset trimestre, quarterly

label variable inf_nacional "Tasa de empleo informal nacional (% PEA ocupada, año móvil)"

scalar inf_urbana_25q2 = 65.1
scalar inf_rural_25q2  = 94.7
scalar inf_cusco_25q2  = 62.2

gen t = _n
gen q = quarter(dofq(trimestre))

*-------------------------------------------------------------------------------
* 2. DESCOMPOSICIÓN DE LA SERIE: FILTRO HODRICK-PRESCOTT Y ESTACIONALIDAD
*-------------------------------------------------------------------------------
tsfilter hp inf_ciclo = inf_nacional, smooth(1600) trend(inf_tend_hp)
label variable inf_tend_hp "Tendencia estructural (Filtro HP, lambda=1600)"
label variable inf_ciclo   "Componente cíclico (Filtro HP)"

* Nota metodológica: serie en año móvil (4 trimestres); la estacionalidad
* trimestral pura está atenuada por construcción y la muestra es corta (T=11).
capture noisily reg inf_nacional t i.q
if _rc == 0 {
    testparm i.q
    scalar pval_estac = r(p)
}
else {
    scalar pval_estac = .
}

gen res_estac_raw = inf_nacional - inf_tend_hp
bysort q: egen factor_estac = mean(res_estac_raw)
sort trimestre
gen inf_desestac = inf_nacional - factor_estac

save "datos_clean/serie_temporal_empleo_clean.dta", replace

twoway (line inf_nacional trimestre, lcolor(navy) lwidth(medthick) msymbol(O) mcolor(navy)) ///
       (line inf_tend_hp  trimestre, lcolor(cranberry) lpattern(dash) lwidth(medthick)), ///
       title("Tasa de Empleo Informal Nacional y Tendencia HP (2022q4 - 2025q2)", size(medsmall)) ///
       subtitle("Serie en años móviles (% de la PEA ocupada)", size(small)) ///
       ytitle("Porcentaje (%)", margin(medium)) ///
       xtitle("Trimestre", margin(small)) ///
       ylabel(70(1)74, angle(horizontal) grid labsize(small)) ///
       xlabel(, labsize(small)) ///
       legend(order(1 "Observada (INEI)" 2 "Tendencia HP (lambda=1600)") pos(1) ring(0) size(small)) ///
       note("Fuente: INEI - EPEN (2T 2025, Cuadro N° 08). Elaboración propia.", size(vsmall)) ///
       graphregion(color(white) margin(l=4 r=4 t=3 b=3)) name(g_descomp, replace)

graph export "resultados_informalidad/01_descomposicion_hp.png", width(1400) replace

*-------------------------------------------------------------------------------
* 3. PARTICIÓN PARA BACKTESTING (TRAIN: 2022q4-2024q3 | TEST: 2024q4-2025q2)
*-------------------------------------------------------------------------------
tsappend, add(6)
replace period_str = string(year(dofq(trimestre))) + "q" + string(quarter(dofq(trimestre))) if missing(period_str)
replace t = _n
replace q = quarter(dofq(trimestre))

gen byte muestra_train = tin(2022q4, 2024q3)
gen byte muestra_test  = tin(2024q4, 2025q2)
gen byte muestra_full  = tin(2022q4, 2025q2)
gen byte horizonte_fc  = tin(2025q3, 2026q4)

* --- MODELO 1: Naïve Plano y Naïve con Deriva ---
quietly summarize inf_nacional if trimestre == tq(2024q3)
scalar y_last_train = r(mean)

quietly summarize inf_nacional if trimestre == tq(2022q4)
scalar y_first_train = r(mean)
scalar drift_train = (y_last_train - y_first_train) / (8 - 1)

gen fc_naive_bt = y_last_train if muestra_test
gen fc_drift_bt = y_last_train + drift_train * (t - 8) if muestra_test

* --- MODELO 2: Holt Lineal (parámetros fijos para evitar iteraciones lentas) ---
capture noisily tssmooth hwinters fc_holt_bt = inf_nacional if muestra_train, parms(0.4 0.2) forecast(3)
if _rc != 0 gen fc_holt_bt = .

* --- MODELO 3: Holt-Winters Estacional (parámetros fijos para evitar iteraciones lentas) ---
capture noisily tssmooth shwinters fc_hw_bt = inf_nacional if muestra_train, parms(0.3 0.1 0.1) forecast(3)
if _rc != 0 gen fc_hw_bt = .

* --- MODELO 4A y 4B: Regresión MCO con Tendencia y Dummies ---
capture noisily reg inf_nacional t i.q if muestra_train
if _rc == 0 {
    predict fc_ols_seas_bt if muestra_test
}
else {
    gen fc_ols_seas_bt = .
}

reg inf_nacional t if muestra_train
predict fc_ols_trend_bt if muestra_test

*-------------------------------------------------------------------------------
* 4. BACKTESTING Y MÉTRICAS DE PRECISIÓN (2024q4 - 2025q2)
*-------------------------------------------------------------------------------
matrix M_eval = J(6, 3, .)
matrix rownames M_eval = "1_Naive_Plano" "2_Naive_Deriva" "3_Holt_Lineal" ///
                         "4_Holt_Winters" "5_MCO_Tend_Estac" "6_MCO_Tendencia"
matrix colnames M_eval = "RMSE" "MAE" "MAPE_pct"

local modelos "fc_naive_bt fc_drift_bt fc_holt_bt fc_hw_bt fc_ols_seas_bt fc_ols_trend_bt"
local row = 1

foreach m of local modelos {
    quietly count if !missing(`m') & muestra_test
    if r(N) > 0 {
        tempvar err sq_err abs_err ape
        gen `err'     = inf_nacional - `m' if muestra_test
        gen `sq_err'  = `err'^2 if muestra_test
        gen `abs_err' = abs(`err') if muestra_test
        gen `ape'     = (abs(`err') / inf_nacional) * 100 if muestra_test

        quietly summarize `sq_err'
        matrix M_eval[`row', 1] = sqrt(r(mean))

        quietly summarize `abs_err'
        matrix M_eval[`row', 2] = r(mean)

        quietly summarize `ape'
        matrix M_eval[`row', 3] = r(mean)
    }
    local ++row
}

matlist M_eval, format(%9.4f) title("Tabla de Evaluación Fuera de Muestra (Test: 2024q4 - 2025q2)")

*-------------------------------------------------------------------------------
* 5. REESTIMACIÓN MUESTRA COMPLETA (T=11) Y PRONÓSTICO (2025q3 - 2026q4)
*-------------------------------------------------------------------------------
capture noisily tssmooth hwinters fc_holt_full = inf_nacional if muestra_full, parms(0.4 0.2) forecast(6)
if _rc != 0 gen fc_holt_full = .

capture noisily tssmooth shwinters fc_hw_full = inf_nacional if muestra_full, parms(0.3 0.1 0.1) forecast(6)
if _rc != 0 gen fc_hw_full = .

capture noisily reg inf_nacional t i.q if muestra_full
if _rc == 0 {
    predict fc_ols_seas_full
    predict se_ols_seas, stdp
    scalar rmse_ols_seas = e(rmse)
    gen se_fc_seas = sqrt(se_ols_seas^2 + rmse_ols_seas^2)
    gen ic_low_seas  = fc_ols_seas_full - invttail(e(df_r), 0.025) * se_fc_seas if horizonte_fc
    gen ic_high_seas = fc_ols_seas_full + invttail(e(df_r), 0.025) * se_fc_seas if horizonte_fc
}
else {
    gen fc_ols_seas_full = .
    gen ic_low_seas = .
    gen ic_high_seas = .
}

reg inf_nacional t if muestra_full
predict fc_ols_trend_full
predict se_ols_trend, stdp
scalar rmse_ols_trend = e(rmse)
gen se_fc_trend = sqrt(se_ols_trend^2 + rmse_ols_trend^2)
gen ic_low_trend  = fc_ols_trend_full - invttail(e(df_r), 0.025) * se_fc_trend if horizonte_fc
gen ic_high_trend = fc_ols_trend_full + invttail(e(df_r), 0.025) * se_fc_trend if horizonte_fc

*-------------------------------------------------------------------------------
* 6. CONTRASTE CON ESCENARIO MACROECONÓMICO BCRP / MEF (2025 - 2026)
*-------------------------------------------------------------------------------
* Escenario referencial consistente con dinámica macroeconómica (no es
* pronóstico oficial directo de informalidad publicado por BCRP o MEF).
gen bcrp_mef_base = 70.7 - 0.20 * (t - 11) if t >= 11
gen bcrp_mef_opt  = 70.7 - 0.30 * (t - 11) if t >= 11

list period_str inf_nacional fc_holt_full fc_hw_full fc_ols_trend_full ///
     ic_low_trend ic_high_trend bcrp_mef_base if t >= 10, noobs sep(0)

export excel period_str inf_nacional inf_tend_hp inf_ciclo fc_holt_full ///
       fc_hw_full fc_ols_seas_full fc_ols_trend_full ic_low_trend ic_high_trend ///
       bcrp_mef_base bcrp_mef_opt using "resultados_informalidad/pronostico_informalidad_peru.xlsx", ///
       firstrow(variables) replace

*-------------------------------------------------------------------------------
* 7. GRÁFICO FINAL COMPARATIVO (SERIES DE TIEMPO VS. BCRP/MEF Y CUSCO)
*-------------------------------------------------------------------------------
local x_cusco = tq(2023q1)

twoway (rarea ic_low_trend ic_high_trend trimestre if horizonte_fc, color(gs14)) ///
       (line inf_nacional trimestre if muestra_full, lcolor(navy) lwidth(medthick) msymbol(O) mcolor(navy)) ///
       (line fc_holt_full trimestre if t >= 11, lcolor(cranberry) lpattern(dash) lwidth(medthick)) ///
       (line fc_hw_full   trimestre if t >= 11, lcolor(forest_green) lpattern(shortdash) lwidth(medthick)) ///
       (line fc_ols_trend_full trimestre if t >= 11, lcolor(dkorange) lpattern(longdash) lwidth(medthick)) ///
       (line bcrp_mef_base trimestre if t >= 11, lcolor(purple) lpattern(dot) lwidth(thick)), ///
       yline(62.2, lcolor(teal) lpattern(dash_dot)) ///
       text(62.9 `x_cusco' "Referencia Cusco 2T-2025: 62.2% (Cuadro N° 22)", place(e) size(vsmall) color(teal)) ///
       title("Pronóstico de la Tasa de Empleo Informal en Perú (2025q3 - 2026q4)", size(medsmall)) ///
       subtitle("Comparación econométrica vs. escenario macroeconómico BCRP / MEF", size(small)) ///
       ytitle("Tasa de empleo informal (%)", margin(medium)) ///
       xtitle("Trimestre", margin(small)) ///
       ylabel(60(2)75, angle(horizontal) grid labsize(small)) ///
       xlabel(, labsize(small)) ///
       legend(order(2 "INEI Observado (2022q4-2025q2)" ///
                    3 "Holt Lineal" ///
                    4 "Holt-Winters" ///
                    5 "MCO Tendencia" ///
                    6 "Consistente BCRP/MEF (Base)" ///
                    1 "IC 95% (MCO)") rows(2) size(vsmall)) ///
       note("Fuente: INEI - EPEN (Ago. 2025, Cuadros N° 08 y N° 22), BCRP y MEF. Elaboración propia.", size(vsmall)) ///
       graphregion(color(white) margin(l=4 r=4 t=3 b=3)) name(g_pronostico_final, replace)

graph export "resultados_informalidad/02_pronostico_vs_bcrp_mef.png", width(1400) replace

log close