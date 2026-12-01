# MATLAB Noise Reduction: Moving Average vs. Exponential Moving Average

A MATLAB hackathon project that removes noise from temperature signals with two causal digital filters, measures how accurate each filter is, and shows the tradeoff between smoothing and delay in an interactive app.

## Hackathon information

| Item | Details |
| --- | --- |
| Event | MATLAB hackathon (repository `mathLabHackton`) |
| Challenge | Reduce noise in time-series signals using two causal filters, a moving average (MA) and an exponential moving average (EMA), and evaluate the tradeoff between noise suppression and response delay |
| Team | Two members. **Teammate A**: filters, synthetic data, filter tests, analysis, README and presentation. **Teammate B**: interactive GUI and GUI acceptance tests |
| Platform | MATLAB R2021b or later, base MATLAB only (no toolboxes) |
| Datasets | Two synthetic datasets with a known clean signal: an El Niño-style climate signal and a CPU chip temperature trace. Neither is real measured data |
| Presentation | 2–3 minute talk, followed by instructor questions (script and prepared answers below) |

**Deliverables**

1. Two filter functions: `movingAvg.m` and `expMovingAvg.m`
2. Reproducible synthetic datasets: `generateData.m`
3. Filter verification against MATLAB built-ins: `testFilters.m`
4. Parameter analysis with eight exported figures: `analysis.m`
5. Interactive GUI and its automated tests: `filterApp.m`, `testFilterApp.m`
6. Presentation and instructor Q&A

**Shared team contract.** Both halves of the project depend on this interface, so neither side changes it:

```matlab
y = movingAvg(x, N)          % causal (trailing) N-point moving average
y = expMovingAvg(x, alpha)   % y(1) = x(1);  y(n) = alpha*x(n) + (1-alpha)*y(n-1)
% elnino_synthetic.csv and chip_synthetic.csv, with columns t, clean, noisy
```

## Project files

| File | Owner | Purpose |
| --- | --- | --- |
| `movingAvg.m` | Teammate A | Causal N-point moving average |
| `expMovingAvg.m` | Teammate A | Exponential moving average |
| `generateData.m` | Teammate A | Writes the two synthetic CSV datasets |
| `testFilters.m` | Teammate A | Checks both filters against MATLAB built-ins and invalid inputs |
| `analysis.m` | Teammate A | RMSE sweeps, delay measurement, eight figures |
| `filterApp.m` | Teammate B | Interactive GUI comparing MA and EMA |
| `testFilterApp.m` | Teammate B | Automated acceptance checks for the GUI |
| `elnino_synthetic.csv`, `chip_synthetic.csv` | Generated | Datasets read by `analysis.m` and `filterApp.m` |

## How to run

Open MATLAB R2021b or later, set the Current Folder to this project folder, and run:

1. `generateData` writes `elnino_synthetic.csv` and `chip_synthetic.csv` (600 samples each, fixed random seed 42).
   The CSVs currently in the repository are placeholder data (480 and 300 rows). `analysis` requires the 600-row versions, so run `generateData` first; it overwrites them.
2. `testFilters` verifies both filters and stops with an error if any check fails.
3. `analysis` prints the results and saves eight PNG figures (300 dpi) to `figures/`.
4. `filterApp` opens the GUI.
5. `testFilterApp` (optional) runs the GUI acceptance checks. It takes about 20–40 seconds; don't touch the mouse while it runs.

## Method

### Synthetic data

- **Climate (El Niño-style):** 600 monthly samples. The clean signal is the sum of three sinusoids with periods of 48, 72 and 30 months (amplitudes 0.55, 0.30 and 0.15 °C). Gaussian noise with a standard deviation of 0.3 °C is added. This is not historical climate data.
- **Chip temperature:** 600 samples at 1 second intervals. The chip idles at 45 °C and heats toward 85 °C under load with a first-order response (time constant 15 s). Heating starts at 120 s and cooling at 420 s. Gaussian noise with a standard deviation of 2 °C is added, plus five +8 °C sensor glitches at random times.

### Filters

- **`movingAvg(x, N)`** averages the current sample and the previous N−1 samples using nested loops. At the start, it averages only the samples available so far, so there is no zero padding and no future data is used. Time complexity is O(L·min(N, L)) for a signal of length L. Extra memory, excluding the output, is O(1) for `double` input; converting other numeric types to `double` can need O(L).
- **`expMovingAvg(x, alpha)`** combines each new measurement with the previous output: `y(n) = alpha*x(n) + (1-alpha)*y(n-1)`. It starts with `y(1) = x(1)` to avoid an artificial starting offset. Time complexity is O(L), and extra memory is O(1) for `double` input (conversion can need O(L)).
- Both filters require a non-empty, real, finite column vector. `N` must be a positive integer and `alpha` must satisfy 0 < alpha ≤ 1. Invalid input raises an error.

### Verification (`testFilters`)

- Compares `movingAvg` with `movmean` and `expMovingAvg` with `filter` on six test signals (a single sample, constant, impulse, step, random and negative random), for N = 1, 2, 5, 10, 20, 40, 50, 100 and alpha = 0.01 to 1. The tolerance is 10⁻¹⁰, and the output must have the same size as the input.
- Confirms that empty, NaN, Inf, row-vector and complex inputs are rejected, along with invalid values of N and alpha.

### Analysis (`analysis`)

- Computes the RMSE (root mean square error against the known clean signal) for N = 1 to 40 and alpha = 0.02 to 1 in steps of 0.02, and selects the minimum for each filter.
- Compares "matched" filter pairs using alpha = 2/(N+1) for N = 5, 10, 15, 20, 30 and 40.
- For the chip, measures the first time the signal crosses 81 °C, which is 90% of the rise (45 + 0.9 × (85 − 45)). The crossing time is linearly interpolated and measured from the start of heating at 120 s. The clean signal itself needs about 34.5 s (15 × ln 10), so a filter's additional delay is its response time minus the clean response time. Noise can trigger an early crossing, so the additional delay can be negative.
- Saves eight figures to `figures/`:
  - `elnino_rmse_sweep.png`, `elnino_best_filters.png`, `elnino_equivalent_filters.png`
  - `chip_rmse_sweep.png`, `chip_best_filters.png`, `chip_equivalent_filters.png`
  - `chip_rmse_vs_delay.png`, `chip_step_response.png`

**Interpretation.** A larger N or a smaller alpha usually smooths more but delays transitions. The matching rule alpha = 2/(N+1) gives both filters the same steady-state white-noise suppression and the same low-frequency delay, but not the same transient response. The best settings depend on the noise and on how fast the signal changes. Results on synthetic models do not prove real-world performance.

### GUI (`filterApp`)

- Loads either built-in dataset or an imported CSV with columns `t`, `noisy` and, optionally, `clean`.
- Moving-average window N from 1 to 50 (default 10) and EMA alpha from 0.01 to 1 (default 0.20), each with a slider and a number field.
- Shows the noisy, clean, MA and EMA signals, plus each filter's RMSE and average delay. Everything updates live while a slider is dragged.
- Includes a control that sets alpha = 2/(N+1), so the EMA has the same average delay as the MA, and a zoom onto the chip's heating step (100–200 s).

## Presentation (2–3 minutes)

Our project compares two causal digital filters using synthetic climate and chip temperature data. We generate known clean signals so that filtering accuracy can be measured directly rather than guessed. The climate model uses slow sinusoidal variations, while the chip model uses a first-order thermal response with a heating and cooling transition. We add Gaussian noise and, for the chip, five sensor glitches.

The moving average uses a finite trailing window. At the beginning we divide by the actual number of available samples, so we never introduce artificial zeros. The exponential moving average instead recursively combines the current measurement and previous output. Its alpha parameter controls how strongly new information influences the result.

We verify both implementations against MATLAB built-in references with a tolerance of 10^-10 and test invalid inputs and boundary cases. We then sweep the parameters and compute RMSE relative to the clean signal. A lower RMSE indicates a closer reconstruction over the full record, but does not necessarily mean a faster response.

For the chip, we measure the first crossing of 81 degrees Celsius, which represents 90 percent of the temperature rise. We distinguish the physical heating time from additional filter delay. We also compare MA and EMA using alpha equals two divided by N plus one. This matches certain steady-state properties, but their transient responses differ. Our conclusion is that filter selection depends on the signal and the application's tolerance for delay. The GUI uses the same two functions and CSV files, allowing users to explore these tradeoffs interactively. Actual numerical results must be obtained by running the analysis.

## Instructor questions

1. **Why causal filters?** In real time, no future samples are available.
2. **Why use smaller windows at the start?** To avoid artificial zero padding.
3. **Why start the EMA with x(1)?** To avoid an artificial initial offset.
4. **What does N = 1 do?** It returns the input unchanged.
5. **What does alpha = 1 do?** It returns the input unchanged.
6. **Why RMSE?** It measures error against the known ground truth, in temperature units.
7. **Why does smoothing introduce delay?** Older observations influence the output.
8. **Why 81 °C?** It is 45 + 0.9 × (85 − 45), which is 90% of the temperature rise.
9. **Can the additional delay be negative?** Yes. Noise can trigger an early first crossing.
10. **Are matched filters identical?** No. The MA gives N equal weights over a finite window, while the EMA gives exponentially decaying weights.

## Validation status

- All scripts and the GUI are in the repository, but the full pipeline has not yet been run in MATLAB.
- The committed CSVs are placeholders until `generateData` is run.
- The figures and numerical results must be produced by running `analysis` in MATLAB.
