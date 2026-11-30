function varargout = testFilterApp()
%TESTFILTERAPP  Automated acceptance checks for filterApp.m (Teammate B's GUI).
%
%   testFilterApp            runs every check and prints PASS/FAIL lines.
%   results = testFilterApp  also returns the results as a struct array.
%
%   It opens filterApp and operates it with MATLAB's App Testing Framework
%   (simulated slider drags, clicks and typing, so the real callbacks run).
%   It compares the results with independent calculations and closes the
%   app at the end. Temporary CSV files go to tempdir and are deleted.
%
%   Run from the project folder in MATLAB R2021b or later (base MATLAB only).
%   Don't touch the mouse while it runs, which takes roughly 20-40 s.
%
%   This is NOT Teammate A's testFilters.m, which tests the filter math.
%   This file tests the GUI and how it uses the shared contract.

    results    = struct('check', {}, 'passed', {}, 'detail', {});
    tempFolder = tempname;
    mkdir(tempFolder);

    fprintf('\nStarting filterApp acceptance checks...\n');
    tc  = matlab.uitest.TestCase.forInteractiveUse;
    fig = filterApp();
    cleaner = onCleanup(@() cleanUp(fig, tempFolder)); %#ok<NASGU>
    api = fig.UserData;
    h   = api.handles;
    drawnow;

    % ---- Checks that use simulated gestures (run first: a modal alert
    %      would block gestures, so alert-producing checks come last) ----
    runCheck('Application launches using filterApp',               @checkLaunch);
    runCheck('El Nino dataset loads by default (labels, filters)', @checkDefaultDataset);
    runCheck('Switching to chip dataset updates plot and labels',  @checkSwitchToChip);
    runCheck('MA slider snaps to integers (drag to 25.4 -> 25)',   @checkNSnap);
    runCheck('MA updates live while dragging (ValueChangingFcn)',  @checkNLive);
    runCheck('N field -> slider synchronization',                  @checkNFieldSync);
    runCheck('alpha field -> slider synchronization',              @checkAlphaFieldSync);
    runCheck('EMA updates on drag and live while dragging',        @checkAlphaLive);
    runCheck('"Use alpha = 2/(N+1)" button sets the correct value', @checkMatchAlpha);
    runCheck('All four visibility checkboxes + dynamic legend',    @checkVisibility);
    runCheck('RMSE values are calculated and displayed correctly', @checkRMSE);
    runCheck('Chip zoom shows 100-200 s, then restores full range', @checkZoom);
    runCheck('N = 1 reproduces the noisy signal (MA)',             @checkNOne);
    runCheck('alpha = 1 reproduces the noisy signal (EMA)',        @checkAlphaOne);
    runCheck('Filter outputs are column vectors of correct length', @checkFilterShapes);
    runCheck('Filters match the shared-contract definitions',      @checkContract);
    runCheck('Custom CSV WITH a clean column works',               @checkCustomWithClean);
    runCheck('Custom CSV WITHOUT a clean column works',            @checkCustomNoClean);
    runCheck('N larger than the dataset length is used unchanged', @checkLargeN);
    % ---- Checks that intentionally trigger error alerts ----
    runCheck('Invalid CSV files: alert shown, previous data kept', @checkInvalidCSVs);
    runCheck('Invalid N / alpha entries are rejected and reverted', @checkInvalidParams);

    % ---- Report ----
    fprintf('\n================ filterApp acceptance checks ================\n');
    for k = 1:numel(results)
        if results(k).passed, tag = 'PASS'; else, tag = 'FAIL'; end
        fprintf('[%s] %-55s %s\n', tag, results(k).check, results(k).detail);
    end
    fprintf('-------------------------------------------------------------\n');
    fprintf('%d of %d checks passed.\n', sum([results.passed]), numel(results));
    fprintf(['\nMANUAL checks (need a person):\n' ...
             '  - Click "Load CSV...", press Cancel: dataset and plot must stay unchanged.\n' ...
             '  - Drag each slider slowly: curves and RMSE must move smoothly while dragging.\n' ...
             '  - Visual style: gray noisy, dashed black clean, blue MA, orange EMA, legend.\n' ...
             '  - Rename movingAvg.m temporarily: a clear "not found" alert must appear.\n' ...
             '  - If the presentation PC runs R2021b, run this test there once.\n\n']);

    if nargout > 0
        varargout{1} = results;
    end

    % =====================================================================
    %  Individual checks: each returns [ok, detail]
    % =====================================================================

    function [ok, detail] = checkLaunch()
        ok = isvalid(fig) && isOn(fig.Visible) && contains(fig.Name, 'MA vs. EMA') ...
             && isstruct(api) && isfield(api, 'getState');
        detail = fig.Name;
    end

    function [ok, detail] = checkDefaultDataset()
        s  = api.getState();
        ok = strcmp(s.data.key, 'elnino') ...
             && strcmp(h.axes.XLabel.String, 'Time (months)') ...
             && strcmp(h.axes.YLabel.String, ['Temperature Anomaly (' char(176) 'C)']) ...
             && s.N == 10 && abs(s.alpha - 0.20) < 1e-12 ...
             && s.data.hasClean && isOn(h.cleanCheck.Enable) && h.cleanCheck.Value ...
             && ~isOn(h.zoomButton.Enable) ...
             && maxDiff(h.maLine.YData,  movingAvg(s.data.noisy, 10))   < 1e-12 ...
             && maxDiff(h.emaLine.YData, expMovingAvg(s.data.noisy, 0.2)) < 1e-12;
        detail = sprintf('%s, %d samples, N=%d, alpha=%.2f', s.data.key, numel(s.data.t), s.N, s.alpha);
    end

    function [ok, detail] = checkSwitchToChip()
        tc.choose(h.datasetDropDown, 'Chip temperature (synthetic)');
        drawnow;
        s  = api.getState();
        ok = strcmp(s.data.key, 'chip') ...
             && strcmp(h.axes.XLabel.String, 'Time (seconds)') ...
             && strcmp(h.axes.YLabel.String, ['Temperature (' char(176) 'C)']) ...
             && isOn(h.zoomButton.Enable) ...
             && maxDiff(h.noisyLine.YData, s.data.noisy) == 0 ...
             && maxDiff(h.maLine.YData, movingAvg(s.data.noisy, s.N)) < 1e-12;
        detail = sprintf('%s, %d samples, t = %g..%g', s.data.key, numel(s.data.t), s.data.t(1), s.data.t(end));
    end

    function [ok, detail] = checkNSnap()
        tc.drag(h.nSlider, h.nSlider.Value, 25.4);
        drawnow;
        s  = api.getState();
        ok = s.N == 25 && h.nSlider.Value == 25 && h.nField.Value == 25 ...
             && maxDiff(h.maLine.YData, movingAvg(s.data.noisy, 25)) < 1e-12;
        detail = sprintf('slider=%g field=%g N=%g', h.nSlider.Value, h.nField.Value, s.N);
    end

    function [ok, detail] = checkNLive()
        % Simulate one mid-drag event. The slider's Value is still 25 here.
        fireCallback(h.nSlider, 'ValueChangingFcn', struct('Value', 33.4));
        s   = api.getState();
        ok1 = s.N == 33 && h.nField.Value == 33 ...
              && maxDiff(h.maLine.YData, movingAvg(s.data.noisy, 33)) < 1e-12;
        % ...then the release event.
        h.nSlider.Value = 33.4;
        fireCallback(h.nSlider, 'ValueChangedFcn', struct('Value', 33.4, 'PreviousValue', 25));
        s  = api.getState();
        ok = ok1 && s.N == 33 && h.nSlider.Value == 33;
        detail = sprintf('mid-drag update ok=%d; after release slider=%g', ok1, h.nSlider.Value);
    end

    function [ok, detail] = checkNFieldSync()
        tc.type(h.nField, 7);
        drawnow;
        s  = api.getState();
        ok = s.N == 7 && h.nSlider.Value == 7 ...
             && maxDiff(h.maLine.YData, movingAvg(s.data.noisy, 7)) < 1e-12;
        detail = sprintf('field=%g slider=%g N=%g', h.nField.Value, h.nSlider.Value, s.N);
    end

    function [ok, detail] = checkAlphaFieldSync()
        tc.type(h.alphaField, 0.35);
        drawnow;
        s  = api.getState();
        ok = abs(s.alpha - 0.35) < 1e-12 && abs(h.alphaSlider.Value - 0.35) < 1e-12 ...
             && maxDiff(h.emaLine.YData, expMovingAvg(s.data.noisy, 0.35)) < 1e-12;
        detail = sprintf('field=%.4f slider=%.4f alpha=%.4f', h.alphaField.Value, h.alphaSlider.Value, s.alpha);
    end

    function [ok, detail] = checkAlphaLive()
        tc.drag(h.alphaSlider, h.alphaSlider.Value, 0.6);
        drawnow;
        s   = api.getState();
        ok1 = abs(s.alpha - 0.6) < 1e-9 && abs(h.alphaField.Value - 0.6) < 1e-9;
        fireCallback(h.alphaSlider, 'ValueChangingFcn', struct('Value', 0.5));
        s   = api.getState();
        ok2 = abs(s.alpha - 0.5) < 1e-12 && abs(h.alphaField.Value - 0.5) < 1e-12 ...
              && maxDiff(h.emaLine.YData, expMovingAvg(s.data.noisy, 0.5)) < 1e-12;
        h.alphaSlider.Value = 0.5;
        fireCallback(h.alphaSlider, 'ValueChangedFcn', struct('Value', 0.5, 'PreviousValue', 0.6));
        ok = ok1 && ok2;
        detail = sprintf('after drag ok=%d, live ok=%d', ok1, ok2);
    end

    function [ok, detail] = checkMatchAlpha()
        tc.type(h.nField, 9);
        tc.press(h.matchButton);
        drawnow;
        s   = api.getState();
        ok1 = abs(s.alpha - 2/10) < 1e-12 && abs(h.alphaSlider.Value - 0.2) < 1e-12 ...
              && abs(h.alphaField.Value - 0.2) < 1e-12 ...
              && maxDiff(h.emaLine.YData, expMovingAvg(s.data.noisy, 0.2)) < 1e-12;
        tc.type(h.nField, 10);
        tc.press(h.matchButton);
        drawnow;
        s   = api.getState();
        ok2 = abs(s.alpha - 2/11) < 1e-12;
        ok  = ok1 && ok2;
        detail = sprintf('N=9 -> alpha=0.2000 (%d), N=10 -> alpha=%.4f (%d)', ok1, s.alpha, ok2);
    end

    function [ok, detail] = checkVisibility()
        boxList  = {h.noisyCheck, h.cleanCheck, h.maCheck, h.emaCheck};
        lineList = {h.noisyLine,  h.cleanLine,  h.maLine,  h.emaLine};
        ok = isOn(h.cleanCheck.Enable) && legendCount() == 4;
        for k2 = 1:4
            tc.press(boxList{k2});               % hide
            drawnow;
            ok = ok && ~isOn(lineList{k2}.Visible) && legendCount() == 3;
            tc.press(boxList{k2});               % show again
            drawnow;
            ok = ok && isOn(lineList{k2}.Visible) && legendCount() == 4;
        end
        detail = sprintf('legend entries now: %d', legendCount());
    end

    function [ok, detail] = checkRMSE()
        s = api.getState();
        expectedMA  = sqrt(mean((movingAvg(s.data.noisy, s.N)        - s.data.clean).^2));
        expectedEMA = sqrt(mean((expMovingAvg(s.data.noisy, s.alpha) - s.data.clean).^2));
        shownMA  = sscanf(h.maRmseLabel.Text,  '%f');
        shownEMA = sscanf(h.emaRmseLabel.Text, '%f');
        if expectedMA < expectedEMA, expectedWinner = 'MA'; else, expectedWinner = 'EMA'; end
        ok = abs(s.maRMSE - expectedMA) < 1e-12 && abs(s.emaRMSE - expectedEMA) < 1e-12 ...
             && abs(shownMA - expectedMA) <= 5e-5 && abs(shownEMA - expectedEMA) <= 5e-5 ...
             && strcmp(h.bestLabel.Text, expectedWinner);
        detail = sprintf('MA %.4f, EMA %.4f -> %s', expectedMA, expectedEMA, h.bestLabel.Text);
    end

    function [ok, detail] = checkZoom()
        s = api.getState();
        tc.press(h.zoomButton);                  % zoom in
        drawnow;
        ok1 = isequal(h.axes.XLim, [100 200]);
        tc.press(h.zoomButton);                  % zoom out
        drawnow;
        ok2 = isequal(h.axes.XLim, [s.data.t(1), s.data.t(end)]);
        tc.choose(h.datasetDropDown, h.datasetDropDown.Items{1});    % El Nino
        drawnow;
        ok3 = ~isOn(h.zoomButton.Enable) && strcmp(api.getState().data.key, 'elnino');
        ok  = ok1 && ok2 && ok3;
        detail = sprintf('zoom-in %d, restore %d, disabled for El Nino %d', ok1, ok2, ok3);
    end

    function [ok, detail] = checkNOne()
        tc.type(h.nField, 1);
        drawnow;
        s  = api.getState();
        d  = maxDiff(h.maLine.YData, s.data.noisy);
        ok = s.N == 1 && d < 1e-12;
        detail = sprintf('max |MA - noisy| = %.3g', d);
        tc.type(h.nField, 10);
    end

    function [ok, detail] = checkAlphaOne()
        tc.type(h.alphaField, 1);
        drawnow;
        s  = api.getState();
        d  = maxDiff(h.emaLine.YData, s.data.noisy);
        ok = s.alpha == 1 && d < 1e-12;
        detail = sprintf('max |EMA - noisy| = %.3g', d);
        tc.type(h.alphaField, 0.2);
    end

    function [ok, detail] = checkFilterShapes()
        x  = api.getState().data.noisy;
        n  = numel(x);
        ok = true;
        for N = [1 2 10 50 n + 7]
            y  = movingAvg(x, N);
            ok = ok && isnumeric(y) && iscolumn(y) && numel(y) == n;
        end
        for a = [0.01 0.2 0.5 1]
            y  = expMovingAvg(x, a);
            ok = ok && isnumeric(y) && iscolumn(y) && numel(y) == n;
        end
        ok = ok && numel(h.maLine.YData) == n && numel(h.emaLine.YData) == n;
        detail = sprintf('%d-by-1 in, %d-by-1 out', n, n);
    end

    function [ok, detail] = checkContract()
        % Reference implementations written straight from the contract text.
        x = api.getState().data.noisy;
        worst = 0;
        for N = [1 3 10 50]
            ref = zeros(size(x));
            for n = 1:numel(x)
                ref(n) = mean(x(max(1, n - N + 1):n));
            end
            worst = max(worst, maxDiff(movingAvg(x, N), ref));
        end
        for a = [0.05 0.2 1]
            ref = zeros(size(x));
            ref(1) = x(1);
            for n = 2:numel(x)
                ref(n) = a * x(n) + (1 - a) * ref(n - 1);
            end
            worst = max(worst, maxDiff(expMovingAvg(x, a), ref));
        end
        ok = worst < 1e-9;
        detail = sprintf('max deviation from definition = %.3g', worst);
    end

    function [ok, detail] = checkCustomWithClean()
        t     = (0:0.5:49.5)';
        clean = sin(2 * pi * t / 10);
        noisy = clean + 0.2 * sin(7.3 * t + 1);      % deterministic "noise" (no RNG)
        file  = fullfile(tempFolder, 'custom_with_clean.csv');
        writetable(table(t, clean, noisy), file);
        loaded = api.loadFile(file);
        drawnow;
        s  = api.getState();
        ok = loaded && strcmp(s.data.key, 'custom') && s.data.hasClean ...
             && isOn(h.cleanCheck.Enable) && ~isOn(h.zoomButton.Enable) ...
             && strcmp(h.axes.XLabel.String, 'Time (t)') ...
             && strcmp(h.datasetDropDown.Value, 'custom') && numel(h.datasetDropDown.Items) == 3 ...
             && isfinite(s.maRMSE) && isfinite(s.emaRMSE);
        detail = sprintf('%s, %d rows, MA RMSE %.4f', h.datasetDropDown.Items{end}, numel(s.data.t), s.maRMSE);
    end

    function [ok, detail] = checkCustomNoClean()
        t     = (1:200)';
        noisy = 3 + sin(t / 9) + 0.3 * cos(5.1 * t);
        file  = fullfile(tempFolder, 'custom_no_clean.csv');
        writetable(table(t, noisy), file);
        loaded = api.loadFile(file);
        drawnow;
        s   = api.getState();
        ok1 = loaded && strcmp(s.data.key, 'custom') && ~s.data.hasClean ...
              && ~isOn(h.cleanCheck.Enable) && ~h.cleanCheck.Value && ~isOn(h.cleanLine.Visible) ...
              && contains(h.bestLabel.Text, 'No clean signal') && contains(h.bestLabel.Text, 'RMSE unavailable') ...
              && strcmp(h.maRmseLabel.Text, 'N/A') && isnan(s.maRMSE);
        % Switch away and back: the imported data is reused from memory.
        tc.choose(h.datasetDropDown, h.datasetDropDown.Items{1});
        tc.choose(h.datasetDropDown, h.datasetDropDown.Items{3});
        drawnow;
        s   = api.getState();
        ok2 = strcmp(s.data.key, 'custom') && numel(s.data.t) == 200;
        ok  = ok1 && ok2;
        detail = sprintf('no-clean UI %d, re-select custom %d', ok1, ok2);
    end

    function [ok, detail] = checkLargeN()
        t     = (1:10)';
        noisy = (1:10)';
        file  = fullfile(tempFolder, 'ten_rows.csv');
        writetable(table(t, noisy), file);
        api.loadFile(file);
        tc.type(h.nField, 30);
        drawnow;
        s  = api.getState();
        cumulativeMean = cumsum(noisy) ./ (1:10)';
        ok = s.N == 30 && h.nSlider.Value == 30 ...
             && maxDiff(h.maLine.YData, cumulativeMean) < 1e-12;
        detail = sprintf('N stays %d for 10 samples; MA(end) = %.2f', s.N, h.maLine.YData(end));
        tc.type(h.nField, 10);
    end

    function [ok, detail] = checkInvalidCSVs()
        before = api.getState();
        cases = {
            'missing_noisy.csv',  sprintf('t,value\n1,2\n2,3\n3,4\n')
            'nan_value.csv',      sprintf('t,clean,noisy\n1,1,1\n2,2,NaN\n3,3,3\n')
            'blank_value.csv',    sprintf('t,clean,noisy\n1,1,1\n2,2,\n3,3,3\n')
            'inf_value.csv',      sprintf('t,noisy\n1,1\n2,Inf\n3,3\n')
            'text_values.csv',    sprintf('t,noisy\n1,abc\n2,def\n3,ghi\n')
            'empty_file.csv',     ''
            'header_only.csv',    sprintf('t,clean,noisy\n')
            'one_row.csv',        sprintf('t,noisy\n1,5\n')
            'time_not_sorted.csv', sprintf('t,noisy\n1,1\n3,2\n2,3\n')
            };
        rejected = 0;
        failedNames = {};
        for c = 1:size(cases, 1)
            file = fullfile(tempFolder, cases{c, 1});
            writeText(file, cases{c, 2});
            nAlerts = numel(api.getAlertLog());
            loaded  = api.loadFile(file);
            after   = api.getState();
            kept    = strcmp(after.data.key, before.data.key) ...
                      && isequal(after.data.noisy, before.data.noisy) ...
                      && isequal(after.maSignal, before.maSignal);
            if ~loaded && kept && numel(api.getAlertLog()) == nAlerts + 1
                rejected = rejected + 1;
            else
                failedNames{end+1} = cases{c, 1}; %#ok<AGROW>
            end
        end
        % A file that does not exist at all
        nAlerts = numel(api.getAlertLog());
        missingOk = ~api.loadFile(fullfile(tempFolder, 'does_not_exist.csv')) ...
                    && numel(api.getAlertLog()) == nAlerts + 1;
        ok = rejected == size(cases, 1) && missingOk;
        detail = sprintf('%d/%d bad files rejected, missing file %d', rejected, size(cases, 1), missingOk);
        if ~isempty(failedNames)
            detail = [detail ' | NOT rejected: ' strjoin(failedNames, ', ')];
        end
    end

    function [ok, detail] = checkInvalidParams()
        s0 = api.getState();
        ok = true;
        for badN = [0, 3.5, 60, -2, NaN, Inf]
            fireCallback(h.nField, 'ValueChangedFcn', struct('Value', badN, 'PreviousValue', s0.N));
            s  = api.getState();
            ok = ok && s.N == s0.N && h.nField.Value == s0.N && h.nSlider.Value == s0.N;
        end
        for badAlpha = [0, 0.005, 1.5, -0.2, NaN]
            fireCallback(h.alphaField, 'ValueChangedFcn', struct('Value', badAlpha, 'PreviousValue', s0.alpha));
            s  = api.getState();
            ok = ok && s.alpha == s0.alpha && h.alphaField.Value == s0.alpha;
        end
        detail = sprintf('N stays %d, alpha stays %.4f', s0.N, s0.alpha);
    end

    % =====================================================================
    %  Helpers
    % =====================================================================

    function runCheck(name, checkFcn)
        try
            [ok, detail] = checkFcn();
            ok = logical(ok);
        catch err
            ok = false;
            detail = ['ERROR: ' err.message];
        end
        results(end+1) = struct('check', name, 'passed', ok, 'detail', detail);
        if ok, tag = 'PASS'; else, tag = 'FAIL'; end
        fprintf('  [%s] %s\n', tag, name);
    end

    function count = legendCount()
        lgd = h.axes.Legend;
        if isempty(lgd) || ~isvalid(lgd)
            count = 0;
        else
            count = numel(lgd.String);
        end
    end
end

% ---- local functions -------------------------------------------------------

function d = maxDiff(a, b)
    if numel(a) ~= numel(b)
        d = Inf;
    else
        d = max(abs(a(:) - b(:)));
    end
end

function tf = isOn(value)
    tf = strcmp(char(value), 'on');      % works for 'on'/'off' and OnOffSwitchState
end

function fireCallback(component, callbackName, eventData)
    % Run a component callback directly with a simulated event (fields only).
    cb = component.(callbackName);
    cb(component, eventData);
end

function writeText(file, txt)
    fid = fopen(file, 'w');
    fwrite(fid, txt, 'char');
    fclose(fid);
end

function cleanUp(fig, tempFolder)
    if isvalid(fig)
        delete(fig);
    end
    if isfolder(tempFolder)
        rmdir(tempFolder, 's');
    end
end
