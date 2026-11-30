function varargout = filterApp()
%FILTERAPP  Interactive noise-reduction dashboard: Moving Average vs. EMA.
%
%   filterApp          opens the app.
%   fig = filterApp    also returns the app's figure handle (used by testFilterApp).
%
%   The app loads a dataset (columns t, noisy and optionally clean), filters
%   the noisy signal with Teammate A's movingAvg (MA) and expMovingAvg (EMA),
%   and shows the filtered signals, each filter's RMSE against the clean
%   signal, and each filter's average delay. Everything updates live while
%   the sliders are being dragged.
%
%   SHARED TEAM CONTRACT (never changed by this file)
%     y = movingAvg(x, N)         causal (trailing) N-point moving average
%     y = expMovingAvg(x, alpha)  y(1)=x(1); y(n)=alpha*x(n)+(1-alpha)*y(n-1)
%     elnino_synthetic.csv, chip_synthetic.csv with columns t, clean, noisy
%   filterApp only CALLS these files. It never re-implements the filters.
%
%   Requires MATLAB R2021b or later. No toolboxes.
%
%   HOW THE CODE IS ORGANIZED
%     The main function (sections 1-4) builds the window ONCE and returns.
%     From then on the app is EVENT-DRIVEN: MATLAB calls one of the nested
%     callback functions (sections 5-14) whenever the user drags a slider,
%     types a value, ticks a box, and so on.
%
%     Nested functions share the main function's variables. So every
%     callback reads and updates the same "state" struct and the same UI
%     handles without global variables.
%
%     Stateless helpers (CSV reading/validation, filter wrappers, RMSE,
%     formatting, layout helpers) are LOCAL functions after the main
%     function's final END. They get everything they need as inputs, so they
%     cannot change the app state by accident.
%
%   See also movingAvg, expMovingAvg, testFilterApp.

%% ========================================================================
%  1. APPLICATION INITIALIZATION AND STATE
%  ========================================================================

    % Folder that contains this file. Built-in datasets are loaded from here,
    % NOT from MATLAB's current folder, so the app works from anywhere.
    appFolder = fileparts(mfilename('fullpath'));

    % Callbacks run later, maybe after the user has changed the current
    % folder. Keeping the app folder on the path guarantees that the
    % movingAvg.m / expMovingAvg.m next to this file are always found.
    % (This MATLAB session only. The saved path is not modified.)
    ensureFolderOnPath(appFolder);

    % Special characters are made with char() so this file stays pure ASCII
    % and shows correctly with any system locale or file encoding.
    SYM = struct('alpha', char(945), 'deg', char(176), 'emDash', char(8212), ...
                 'enDash', char(8211), 'nTilde', char(241), 'dot', char(183));

    APP_TITLE = ['Noise Reduction ' SYM.emDash ' MA vs. EMA'];

    % Parameter ranges and defaults
    N_LIMITS      = [1 50];
    N_DEFAULT     = 10;
    ALPHA_LIMITS  = [0.01 1];
    ALPHA_DEFAULT = 0.20;
    ZOOM_XLIM     = [100 200];                                  % seconds
    ZOOM_LABEL    = ['Step Response (100' SYM.enDash '200 s)'];

    % Colors and fonts used everywhere (one place to restyle the app)
    STYLE = struct( ...
        'bg',           [0.945 0.953 0.969], ...   % window background
        'header',       [0.118 0.200 0.329], ...   % title bar (navy)
        'headerText',   [1 1 1], ...
        'headerSub',    [0.780 0.850 0.950], ...
        'panelBg',      [1 1 1], ...
        'cardBg',       [0.973 0.979 0.988], ...
        'sectionTitle', [0.118 0.200 0.329], ...
        'text',         [0.150 0.170 0.200], ...
        'muted',        [0.420 0.450 0.500], ...
        'noisy',        [0.720 0.720 0.720], ...   % light gray, thin
        'noisyText',    [0.450 0.450 0.450], ...
        'clean',        [0.100 0.100 0.100], ...   % near-black, dashed
        'ma',           [0.000 0.447 0.741], ...   % blue
        'ema',          [0.850 0.325 0.098]);      % orange

    % Built-in datasets: file name plus how to label and handle each one.
    BUILTIN = struct( ...
        'key',       {'elnino', 'chip'}, ...
        'label',     {['El Ni' SYM.nTilde 'o (synthetic)'], 'Chip temperature (synthetic)'}, ...
        'fileName',  {'elnino_synthetic.csv', 'chip_synthetic.csv'}, ...
        'xLabel',    {'Time (months)', 'Time (seconds)'}, ...
        'yLabel',    {['Temperature Anomaly (' SYM.deg 'C)'], ['Temperature (' SYM.deg 'C)']}, ...
        'timeUnit',  {'months', 's'}, ...
        'valueUnit', {[SYM.deg 'C'], [SYM.deg 'C']}, ...
        'zoomable',  {false, true});

    % Imported CSV files: units are unknown, so the labels are generic.
    CUSTOM_META = struct('key', 'custom', 'label', '', 'fileName', '', ...
        'xLabel', 'Time (t)', 'yLabel', 'Signal value', ...
        'timeUnit', '', 'valueUnit', '', 'zoomable', false);

    % ---- Application state ----------------------------------------------
    % Everything the app knows is in this one struct. Callbacks change it,
    % and the plot and labels are always redrawn FROM it.
    state = struct( ...
        'data',          [], ...            % active dataset struct ([] until one loads)
        'customData',    [], ...            % last successfully imported CSV
        'N',             N_DEFAULT, ...
        'alpha',         ALPHA_DEFAULT, ...
        'maSignal',      [], ...            % cached movingAvg(noisy, N)
        'emaSignal',     [], ...            % cached expMovingAvg(noisy, alpha)
        'maRMSE',        NaN, ...
        'emaRMSE',       NaN, ...
        'showCleanPref', true, ...          % user's choice for the Clean checkbox
        'lastFolder',    appFolder);        % start folder for "Load CSV..."

    % Alert bookkeeping (separate from the data state on purpose)
    alertIsOpen    = false;
    lastAlertTitle = '';
    alertLog       = {};                    % every alert message (read by testFilterApp)

%% ========================================================================
%  2. FIGURE AND LAYOUT CREATION
%  ========================================================================
%  Nested grid layouts (no pixel positions), so the window resizes cleanly:
%
%     +------------------------------ header ------------------------------+
%     | controls (scrolls if needed) |               plot                  |
%     |                              |-------------------------------------|
%     |                              |      performance (RMSE, delay)      |
%     +------------------------------+-------------------------------------+

    screenSize = get(groot, 'ScreenSize');
    figWidth   = max(960, min(1320, screenSize(3) - 80));
    figHeight  = max(640, min(780,  screenSize(4) - 120));
    fig = uifigure( ...
        'Name',     APP_TITLE, ...
        'Position', [max(20, round((screenSize(3) - figWidth) / 2)), ...
                     max(40, round((screenSize(4) - figHeight) / 2)), ...
                     figWidth, figHeight], ...
        'Color',    STYLE.bg, ...
        'Visible',  'off');                 % shown once everything is built

    mainGrid = uigridlayout(fig, [3 2]);
    mainGrid.RowHeight     = {52, '1x', 184};
    mainGrid.ColumnWidth   = {320, '1x'};
    mainGrid.Padding       = [12 12 12 12];
    mainGrid.RowSpacing    = 10;
    mainGrid.ColumnSpacing = 12;
    setIfSupported(mainGrid, 'BackgroundColor', STYLE.bg);

    % Header bar across both columns
    headerPanel = uipanel(mainGrid, 'BorderType', 'none', 'BackgroundColor', STYLE.header);
    placeInGrid(headerPanel, 1, [1 2]);
    headerGrid = uigridlayout(headerPanel, [1 2]);
    headerGrid.ColumnWidth = {'1x', '1x'};
    headerGrid.Padding     = [16 4 16 4];
    setIfSupported(headerGrid, 'BackgroundColor', STYLE.header);
    headerTitle = uilabel(headerGrid, 'Text', APP_TITLE, 'FontSize', 20, ...
        'FontWeight', 'bold', 'FontColor', STYLE.headerText);
    placeInGrid(headerTitle, 1, 1);
    headerSubtitle = uilabel(headerGrid, 'FontSize', 12, 'FontColor', STYLE.headerSub, ...
        'HorizontalAlignment', 'right', 'Text', ...
        ['Moving Average vs. Exponential Moving Average  ' SYM.dot '  smoothing, accuracy and delay']);
    placeInGrid(headerSubtitle, 1, 2);

    % Left column: stack of control sections (spans rows 2-3)
    controlGrid = uigridlayout(mainGrid, [6 1]);
    placeInGrid(controlGrid, [2 3], 1);
    controlGrid.RowHeight  = {124, 118, 152, 148, 98, '1x'};
    controlGrid.Padding    = [0 0 0 0];
    controlGrid.RowSpacing = 10;
    setIfSupported(controlGrid, 'BackgroundColor', STYLE.bg);
    setIfSupported(controlGrid, 'Scrollable', 'on');        % small screens: scroll

    % Right column, top: plot card
    plotPanel = uipanel(mainGrid, 'BorderType', 'line', 'BackgroundColor', STYLE.panelBg);
    placeInGrid(plotPanel, 2, 2);
    plotGrid = uigridlayout(plotPanel, [1 1]);
    plotGrid.Padding = [8 8 8 8];
    setIfSupported(plotGrid, 'BackgroundColor', STYLE.panelBg);

    % Right column, bottom: performance metrics
    metricsPanel = uipanel(mainGrid, 'Title', 'Performance', 'FontSize', 13, ...
        'FontWeight', 'bold', 'ForegroundColor', STYLE.sectionTitle, ...
        'BackgroundColor', STYLE.panelBg);
    placeInGrid(metricsPanel, 3, 2);
    metricsGrid = uigridlayout(metricsPanel, [2 5]);
    metricsGrid.RowHeight     = {'1x', 42};
    metricsGrid.ColumnWidth   = {'1x', '1x', '0.75x', '0.75x', '1.4x'};
    metricsGrid.Padding       = [10 8 10 6];
    metricsGrid.RowSpacing    = 6;
    metricsGrid.ColumnSpacing = 10;
    setIfSupported(metricsGrid, 'BackgroundColor', STYLE.panelBg);

%% ========================================================================
%  3. UI CONTROL CREATION
%  ========================================================================

    % ---- Dataset ----------------------------------------------------------
    dsGrid = createSection(controlGrid, 1, 'Dataset', {26, 26, 18}, {'1x'}, STYLE);

    datasetDropDown = uidropdown(dsGrid, ...
        'Items',     {BUILTIN.label}, ...
        'ItemsData', {BUILTIN.key}, ...
        'Value',     BUILTIN(1).key, ...
        'FontSize',  12, ...
        'ValueChangedFcn', @onDatasetChanged);
    placeInGrid(datasetDropDown, 1, 1);

    loadButton = uibutton(dsGrid, 'push', 'Text', 'Load CSV...', 'FontSize', 12, ...
        'ButtonPushedFcn', @onLoadCSV);
    placeInGrid(loadButton, 2, 1);
    setIfSupported(loadButton, 'Tooltip', 'Open a CSV file with columns t and noisy (optional: clean).');

    datasetInfoLabel = uilabel(dsGrid, 'Text', '', 'FontSize', 11, 'FontColor', STYLE.muted);
    placeInGrid(datasetInfoLabel, 3, 1);

    % ---- Moving Average (MA) ---------------------------------------------
    maGrid = createSection(controlGrid, 2, 'Moving Average (MA)', {26, 44}, {'1x', 72}, STYLE);

    nLabel = uilabel(maGrid, 'Text', 'Window size N', 'FontSize', 12, ...
        'FontWeight', 'bold', 'FontColor', STYLE.ma);
    placeInGrid(nLabel, 1, 1);

    % No 'Limits' on purpose: out-of-range entries reach onNChanged, which
    % explains the problem with a uialert instead of silently rejecting it.
    nField = uieditfield(maGrid, 'numeric', 'Value', N_DEFAULT, ...
        'ValueDisplayFormat', '%g', 'RoundFractionalValues', 'off', ...
        'HorizontalAlignment', 'center', 'FontSize', 12, ...
        'ValueChangedFcn', @onNChanged);
    placeInGrid(nField, 1, 2);
    setIfSupported(nField, 'Tooltip', sprintf('Whole number from %d to %d', N_LIMITS));

    nSlider = uislider(maGrid, 'Limits', N_LIMITS, 'Value', N_DEFAULT, ...
        'MajorTicks', [1 10 20 30 40 50], 'MinorTicks', N_LIMITS(1):N_LIMITS(2), ...
        'FontSize', 10, ...
        'ValueChangingFcn', @onNChanging, ...   % fires continuously while dragging
        'ValueChangedFcn',  @onNChanged);       % fires once on release
    placeInGrid(nSlider, 2, [1 2]);
    setIfSupported(nSlider, 'Step', 1);         % native snapping in newer releases
    setIfSupported(nSlider, 'Tooltip', 'Drag to change the MA window (whole samples).');

    % ---- Exponential Moving Average (EMA) ---------------------------------
    emaGrid = createSection(controlGrid, 3, 'Exponential Moving Average (EMA)', ...
        {26, 44, 28}, {'1x', 72}, STYLE);

    alphaLabel = uilabel(emaGrid, 'Text', ['Smoothing factor ' SYM.alpha], 'FontSize', 12, ...
        'FontWeight', 'bold', 'FontColor', STYLE.ema);
    placeInGrid(alphaLabel, 1, 1);

    alphaField = uieditfield(emaGrid, 'numeric', 'Value', ALPHA_DEFAULT, ...
        'ValueDisplayFormat', '%.4f', 'HorizontalAlignment', 'center', 'FontSize', 12, ...
        'ValueChangedFcn', @onAlphaChanged);
    placeInGrid(alphaField, 1, 2);
    setIfSupported(alphaField, 'Tooltip', sprintf('Number from %.2f to %g', ALPHA_LIMITS));

    alphaSlider = uislider(emaGrid, 'Limits', ALPHA_LIMITS, 'Value', ALPHA_DEFAULT, ...
        'MajorTicks', [0.01 0.25 0.5 0.75 1], 'MinorTicks', 0.05:0.05:1, ...
        'FontSize', 10, ...
        'ValueChangingFcn', @onAlphaChanging, ...
        'ValueChangedFcn',  @onAlphaChanged);
    placeInGrid(alphaSlider, 2, [1 2]);
    setIfSupported(alphaSlider, 'Tooltip', ...
        ['Small ' SYM.alpha ' = smoother but slower; large ' SYM.alpha ' = follows the input closely.']);

    matchButton = uibutton(emaGrid, 'push', 'Text', ['Use ' SYM.alpha ' = 2/(N+1)'], ...
        'FontSize', 12, 'ButtonPushedFcn', @onMatchAlpha);
    placeInGrid(matchButton, 3, [1 2]);
    setIfSupported(matchButton, 'Tooltip', ...
        ['Sets ' SYM.alpha ' = 2/(N+1): the EMA then has the same average delay as the MA.']);

    % ---- Signal visibility -------------------------------------------------
    visGrid = createSection(controlGrid, 4, 'Signal Visibility', {22, 22, 22, 22}, {'1x'}, STYLE);

    noisyCheck = uicheckbox(visGrid, 'Text', 'Noisy Signal', 'Value', true, ...
        'FontSize', 12, 'FontColor', STYLE.noisyText, 'ValueChangedFcn', @onVisibilityChanged);
    placeInGrid(noisyCheck, 1, 1);
    cleanCheck = uicheckbox(visGrid, 'Text', 'Clean Signal', 'Value', true, ...
        'FontSize', 12, 'FontColor', STYLE.clean, 'ValueChangedFcn', @onVisibilityChanged);
    placeInGrid(cleanCheck, 2, 1);
    maCheck = uicheckbox(visGrid, 'Text', 'Moving Average (MA)', 'Value', true, ...
        'FontSize', 12, 'FontColor', STYLE.ma, 'ValueChangedFcn', @onVisibilityChanged);
    placeInGrid(maCheck, 3, 1);
    emaCheck = uicheckbox(visGrid, 'Text', 'Exponential Moving Average (EMA)', 'Value', true, ...
        'FontSize', 12, 'FontColor', STYLE.ema, 'ValueChangedFcn', @onVisibilityChanged);
    placeInGrid(emaCheck, 4, 1);

    % ---- Visualization settings --------------------------------------------
    vizGrid = createSection(controlGrid, 5, 'Visualization Settings', {32, 18}, {'1x'}, STYLE);

    zoomButton = uibutton(vizGrid, 'state', 'Text', ['Zoom into ' ZOOM_LABEL], ...
        'Value', false, 'Enable', 'off', 'FontSize', 12, ...
        'ValueChangedFcn', @onZoomChanged);
    placeInGrid(zoomButton, 1, 1);
    setIfSupported(zoomButton, 'Tooltip', ...
        'Zoom the time axis onto the temperature step to compare filter delay.');

    zoomHint = uilabel(vizGrid, 'Text', '', 'FontSize', 11, 'FontColor', STYLE.muted);
    placeInGrid(zoomHint, 2, 1);

    % ---- Performance cards (bottom panel) -----------------------------------
    maCard    = createCard(metricsGrid, 1, 'MA RMSE',  STYLE.ma,   STYLE);
    emaCard   = createCard(metricsGrid, 2, 'EMA RMSE', STYLE.ema,  STYLE);
    nCard     = createCard(metricsGrid, 3, 'Current N', STYLE.text, STYLE);
    alphaCard = createCard(metricsGrid, 4, ['Current ' SYM.alpha], STYLE.text, STYLE);
    bestCard  = createCard(metricsGrid, 5, 'Lower RMSE (accuracy)', STYLE.text, STYLE);
    setIfSupported(maCard.caption,  'Tooltip', 'RMSE = sqrt(mean((MA - clean).^2))');
    setIfSupported(emaCard.caption, 'Tooltip', 'RMSE = sqrt(mean((EMA - clean).^2))');

    noteLabel = uilabel(metricsGrid, 'Text', '', 'FontSize', 11, ...
        'FontColor', STYLE.text, 'VerticalAlignment', 'top');
    placeInGrid(noteLabel, 2, [1 5]);
    setIfSupported(noteLabel, 'WordWrap', 'on');

%% ========================================================================
%  4. PLOT INITIALIZATION
%  ========================================================================
%  The four line objects are created ONCE here. Later updates only change
%  their XData / YData / Visible properties. That is much faster than
%  clearing and re-plotting, and it is what makes live dragging smooth.

    ax = uiaxes(plotGrid);
    ax.FontSize  = 12;
    ax.Box       = 'on';
    ax.XGrid     = 'on';
    ax.YGrid     = 'on';
    ax.GridAlpha = 0.15;
    ax.LineWidth = 0.75;
    ax.Title.Interpreter  = 'none';      % e.g. "my_data.csv": "_" must not become a subscript
    ax.XLabel.Interpreter = 'none';
    ax.YLabel.Interpreter = 'none';
    if isprop(ax, 'Subtitle')
        ax.Subtitle.Interpreter = 'none';
        ax.Subtitle.Color       = STYLE.muted;
    end

    % Drawing order = stacking order: noisy at the back, filters on top.
    noisyLine = line(ax, NaN, NaN, 'Color', STYLE.noisy, 'LineWidth', 0.8, ...
        'DisplayName', 'Noisy signal');
    cleanLine = line(ax, NaN, NaN, 'Color', STYLE.clean, 'LineWidth', 1.4, 'LineStyle', '--', ...
        'DisplayName', 'Clean signal (ground truth)');
    maLine    = line(ax, NaN, NaN, 'Color', STYLE.ma,  'LineWidth', 1.9, ...
        'DisplayName', 'Moving Average (MA)');
    emaLine   = line(ax, NaN, NaN, 'Color', STYLE.ema, 'LineWidth', 1.9, ...
        'DisplayName', 'Exponential Moving Average (EMA)');

    % ---- Test hooks: used only by testFilterApp.m -------------------------
    uiHandles = struct( ...
        'figure', fig, 'axes', ax, ...
        'datasetDropDown', datasetDropDown, 'loadButton', loadButton, ...
        'nSlider', nSlider, 'nField', nField, ...
        'alphaSlider', alphaSlider, 'alphaField', alphaField, 'matchButton', matchButton, ...
        'noisyCheck', noisyCheck, 'cleanCheck', cleanCheck, ...
        'maCheck', maCheck, 'emaCheck', emaCheck, 'zoomButton', zoomButton, ...
        'noisyLine', noisyLine, 'cleanLine', cleanLine, 'maLine', maLine, 'emaLine', emaLine, ...
        'maRmseLabel', maCard.value, 'emaRmseLabel', emaCard.value, ...
        'bestLabel', bestCard.value, 'noteLabel', noteLabel);
    fig.UserData = struct( ...
        'handles',     uiHandles, ...
        'getState',    @getState, ...       % nested handles see the LIVE state
        'getAlertLog', @getAlertLog, ...
        'loadFile',    @loadCustomFile);    % import a CSV without the file dialog

    % ---- Start-up -----------------------------------------------------------
    updatePlot('all');
    applyVisibility();
    updateMetrics();
    fig.Visible = 'on';
    drawnow;
    loadInitialDataset();

    if nargout > 0
        varargout{1} = fig;
    end

%% ========================================================================
%  5. DATASET LOADING AND VALIDATION
%  ========================================================================
%  The local functions loadDataset / validateDataset (bottom of file) read
%  and check a CSV. They either return a COMPLETE, valid dataset or throw an
%  error, and they never touch the app state. The nested functions below
%  decide what to do with the result. The app switches to a new dataset only
%  after it has fully loaded AND both filters have run on it successfully.

    function data = loadBuiltinDataset(index)
        % Load one of the two team datasets from the app folder.
        meta     = BUILTIN(index);
        filePath = fullfile(appFolder, meta.fileName);
        if ~isfile(filePath)
            error('filterApp:fileNotFound', ...
                ['The dataset file "%s" was not found in the app folder:\n%s\n\n' ...
                 'It is created by Teammate A''s generateData.m. Run generateData ' ...
                 '(or copy the CSV file into this folder), then select the dataset again.'], ...
                meta.fileName, appFolder);
        end
        data = loadDataset(filePath, meta);
    end

    function ok = activateDataset(candidate)
        % Make CANDIDATE the active dataset, all or nothing. The filters run
        % first, and nothing on screen changes unless they succeed.
        previousData = state.data;
        state.data   = candidate;
        ok = recalculateFilters('both');
        if ~ok
            state.data = previousData;      % roll back: the old dataset stays active
            return
        end
        configureControlsForDataset();
        updatePlot('all');
        applyVisibility();
        applyXLimits();
        updateMetrics();
    end

    function configureControlsForDataset()
        % Adapt axis labels and enable/disable controls for the active dataset.
        d = state.data;
        ax.XLabel.String = d.xLabel;
        ax.YLabel.String = d.yLabel;

        % The Clean checkbox only makes sense when ground truth exists.
        if d.hasClean
            cleanCheck.Enable = 'on';
            cleanCheck.Value  = state.showCleanPref;
            cleanText = 'with clean signal';
        else
            cleanCheck.Value  = false;
            cleanCheck.Enable = 'off';
            cleanText = 'no clean signal';
        end

        % The 100-200 s step-response zoom only applies to the chip dataset.
        zoomButton.Value  = false;
        zoomButton.Enable = onOff(d.zoomable);
        if d.zoomable
            zoomHint.Text = 'Compare how fast MA and EMA follow the step.';
        else
            zoomHint.Text = 'Available for the chip-temperature dataset only.';
        end

        % (The dropdown already names the dataset; the tooltip shows the full path.)
        datasetInfoLabel.Text = sprintf('%d samples  %s  %s', numel(d.t), SYM.dot, cleanText);
        setIfSupported(datasetInfoLabel, 'Tooltip', d.filePath);
    end

    function loadInitialDataset()
        % At start-up, use the first built-in dataset that loads.
        problems = {};
        for b = 1:numel(BUILTIN)
            try
                candidate = loadBuiltinDataset(b);
            catch err
                problems{end+1} = err.message; %#ok<AGROW>
                continue
            end
            if activateDataset(candidate)
                datasetDropDown.Value = BUILTIN(b).key;
                if ~isempty(problems)
                    showAlert('Dataset not found', strjoin(problems, newline), 'warning');
                end
            end
            return      % (if the filters failed, that error has already been shown)
        end
        zoomHint.Text = 'Available for the chip-temperature dataset only.';
        showAlert('No dataset loaded', [strjoin(problems, [newline newline]) ...
            newline newline 'You can still click "Load CSV..." to open your own file.'], 'error');
    end

%% ========================================================================
%  6. FILTER CALCULATION
%  ========================================================================

    function ok = recalculateFilters(part)
        % Re-run only the filter whose input changed:
        %   'ma'   -> N changed           'ema'  -> alpha changed
        %   'both' -> a new dataset was loaded
        % Visibility and zoom changes never come here: nothing to recompute.
        % New results are stored only if every requested filter succeeded.
        ok = true;
        if isempty(state.data)
            return
        end
        doMA   = any(strcmp(part, {'ma', 'both'}));
        doEMA  = any(strcmp(part, {'ema', 'both'}));
        newMA  = state.maSignal;
        newEMA = state.emaSignal;
        try
            if doMA
                newMA = computeMA(state.data.noisy, state.N);           % -> movingAvg
            end
            if doEMA
                newEMA = computeEMA(state.data.noisy, state.alpha);     % -> expMovingAvg
            end
        catch err
            ok = false;
            showAlert('Filter error', err.message, 'error');
            return
        end
        state.maSignal  = newMA;
        state.emaSignal = newEMA;
    end

%% ========================================================================
%  7. PLOT AND RMSE UPDATES
%  ========================================================================

    function updatePlot(part)
        % Update the EXISTING line objects. Nothing is ever re-plotted.
        %   'all'        -> new dataset: every line gets new data
        %   'ma' / 'ema' -> only that filter's YData changed
        if isempty(state.data)
            set([noisyLine, cleanLine, maLine, emaLine], 'XData', NaN, 'YData', NaN);
            updatePlotTitle();
            return
        end
        t = state.data.t;
        switch part
            case 'all'
                set(noisyLine, 'XData', t, 'YData', state.data.noisy);
                if state.data.hasClean
                    set(cleanLine, 'XData', t, 'YData', state.data.clean);
                else
                    set(cleanLine, 'XData', NaN, 'YData', NaN);
                end
                set(maLine,  'XData', t, 'YData', state.maSignal);
                set(emaLine, 'XData', t, 'YData', state.emaSignal);
            case 'ma'
                maLine.YData = state.maSignal;
            case 'ema'
                emaLine.YData = state.emaSignal;
        end
        updatePlotTitle();
    end

    function updatePlotTitle()
        if isempty(state.data)
            mainText = 'No dataset loaded';
            subText  = 'Choose a dataset or click "Load CSV..."';
        else
            mainText = state.data.label;
            if isZoomActive()
                mainText = [mainText '  ' SYM.emDash '  ' ZOOM_LABEL];
            end
            subText = sprintf('MA: N = %d          EMA: %s = %.4f', state.N, SYM.alpha, state.alpha);
        end
        setPlotTitle(ax, mainText, subText);
    end

    function updateMetrics()
        % Refresh the performance cards from the cached filter outputs.
        % No filtering happens here, so this is cheap enough for live dragging.
        matchedAlpha = 2 / (state.N + 1);
        nCard.value.Text     = sprintf('%d', state.N);
        nCard.sub.Text       = 'samples in the MA window';
        alphaCard.value.Text = sprintf('%.4f', state.alpha);
        alphaCard.sub.Text   = sprintf('2/(N+1) = %.4f', matchedAlpha);

        % Average delay = centre of mass of each filter's weights, in samples:
        %   MA : weight 1/N on each of the last N samples  -> (N-1)/2
        %   EMA: weight alpha*(1-alpha)^k on sample n-k    -> (1-alpha)/alpha
        % With alpha = 2/(N+1) the two delays are exactly equal.
        maDelay  = (state.N - 1) / 2;
        emaDelay = (1 - state.alpha) / state.alpha;
        maCard.sub.Text  = ['avg. delay ' formatDelay(maDelay,  state.data)];
        emaCard.sub.Text = ['avg. delay ' formatDelay(emaDelay, state.data)];

        if isempty(state.data)
            state.maRMSE  = NaN;
            state.emaRMSE = NaN;
            maCard.value.Text  = '-';
            emaCard.value.Text = '-';
            setBestCard('-', '', STYLE.muted, 20);
            noteLabel.Text = 'Load a dataset to see the RMSE and the delay of each filter.';
            return
        end

        if state.data.hasClean
            % RMSE = sqrt(mean((filtered - clean).^2)): accuracy vs. ground truth
            state.maRMSE  = computeRMSE(state.maSignal,  state.data.clean);
            state.emaRMSE = computeRMSE(state.emaSignal, state.data.clean);
            maCard.value.Text  = formatWithUnit(state.maRMSE,  state.data.valueUnit);
            emaCard.value.Text = formatWithUnit(state.emaRMSE, state.data.valueUnit);
            [winner, detail, winnerColor] = compareRMSE(state.maRMSE, state.emaRMSE, STYLE);
            % Baseline: how far the UNFILTERED signal is from the truth.
            noisyRMSE = computeRMSE(state.data.noisy, state.data.clean);
            setBestCard(winner, {detail, ['Unfiltered noisy: ' ...
                formatWithUnit(noisyRMSE, state.data.valueUnit)]}, winnerColor, 20);
        else
            % No ground truth, so no RMSE.
            state.maRMSE  = NaN;
            state.emaRMSE = NaN;
            maCard.value.Text  = 'N/A';
            emaCard.value.Text = 'N/A';
            setBestCard(['No clean signal ' SYM.emDash ' RMSE unavailable'], ...
                'RMSE needs a ground-truth "clean" column.', STYLE.muted, 12);
        end

        % Accuracy and delay are different things. Say so explicitly.
        note = ['RMSE = ACCURACY (distance from the clean signal).  Delay = SPEED ' ...
                '(how late the output reacts).  A lower RMSE does not mean a faster response.'];
        if abs(state.alpha - matchedAlpha) < 5e-5
            note = [note '  Now ' SYM.alpha ' = 2/(N+1): both filters have the same ' ...
                    'average delay, so the RMSE comparison is fair.'];
        end
        if state.N > numel(state.data.t)
            note = [note sprintf(['  N = %d is larger than the %d samples, so MA ' ...
                    'averages all samples available so far.'], state.N, numel(state.data.t))];
        end
        noteLabel.Text = note;
    end

    function setBestCard(valueText, detailText, color, fontSize)
        bestCard.value.FontSize  = fontSize;
        bestCard.value.FontColor = color;
        bestCard.value.Text      = valueText;
        bestCard.sub.Text        = detailText;
    end

%% ========================================================================
%  8. SLIDER AND NUMERIC FIELD CALLBACKS
%  ========================================================================
%  Each slider has two callbacks:
%    ValueChangingFcn -> fires many times WHILE dragging (live preview)
%    ValueChangedFcn  -> fires once when the drag ends (final value)
%  The numeric fields share the ValueChangedFcn of their slider.

    function onNChanging(~, event)
        % LIVE: the N slider is being dragged. event.Value is the thumb
        % position right now. The slider's own Value property still holds
        % the old value until the mouse button is released.
        newN = clampValue(round(event.Value), N_LIMITS);    % integers only
        nField.Value = newN;                                 % keep the field in sync
        if newN ~= state.N                                   % same integer: nothing to do
            applyN(newN);
        end
        drawnow limitrate     % redraw at most ~20 times/s; extra frames are skipped
    end

    function onNChanged(src, event)
        % COMMITTED: slider released, or a value typed into the N field.
        if isequal(src, nField)
            newN = event.Value;
            if ~isValidN(newN, N_LIMITS)
                nField.Value = state.N;                      % undo the invalid entry
                showAlert('Invalid window size N', sprintf( ...
                    'N must be a whole number from %d to %d.\nYou entered: %s', ...
                    N_LIMITS(1), N_LIMITS(2), num2str(newN)), 'error');
                return
            end
        else
            newN = clampValue(round(src.Value), N_LIMITS);   % snap to an integer
        end
        applyN(newN);
        nSlider.Value = state.N;    % both controls show the N actually in use
        nField.Value  = state.N;
    end

    function applyN(newN)
        % Try a new N. If movingAvg fails, the previous N and plot are kept.
        if newN == state.N
            return
        end
        oldN    = state.N;
        state.N = newN;
        if ~recalculateFilters('ma')        % only MA depends on N
            state.N = oldN;
            return
        end
        updatePlot('ma');
        updateMetrics();
    end

    function onAlphaChanging(~, event)
        % LIVE: the alpha slider is being dragged (see onNChanging).
        newAlpha = clampValue(event.Value, ALPHA_LIMITS);
        alphaField.Value = newAlpha;
        applyAlpha(newAlpha);
        drawnow limitrate
    end

    function onAlphaChanged(src, event)
        % COMMITTED: slider released, or a value typed into the alpha field.
        if isequal(src, alphaField)
            newAlpha = event.Value;
            if ~isValidAlpha(newAlpha, ALPHA_LIMITS)
                alphaField.Value = state.alpha;
                showAlert(['Invalid smoothing factor ' SYM.alpha], sprintf( ...
                    '%s must be a number from %.2f to %g.\nYou entered: %s', ...
                    SYM.alpha, ALPHA_LIMITS(1), ALPHA_LIMITS(2), num2str(newAlpha)), 'error');
                return
            end
        else
            newAlpha = clampValue(src.Value, ALPHA_LIMITS);
        end
        applyAlpha(newAlpha);
        alphaSlider.Value = state.alpha;
        alphaField.Value  = state.alpha;
    end

    function applyAlpha(newAlpha)
        % Try a new alpha. If expMovingAvg fails, the previous alpha is kept.
        if newAlpha == state.alpha
            return
        end
        oldAlpha    = state.alpha;
        state.alpha = newAlpha;
        if ~recalculateFilters('ema')       % only EMA depends on alpha
            state.alpha = oldAlpha;
            return
        end
        updatePlot('ema');
        updateMetrics();
    end

%% ========================================================================
%  9. DATASET SELECTION CALLBACK
%  ========================================================================

    function onDatasetChanged(src, event)
        % CSV files are read only here (and in Load CSV), never while dragging.
        selectedKey = event.Value;
        try
            if strcmp(selectedKey, 'custom')
                candidate = state.customData;    % already validated, kept in memory
            else
                candidate = loadBuiltinDataset(find(strcmp({BUILTIN.key}, selectedKey), 1));
            end
        catch err
            src.Value = event.PreviousValue;     % undo the selection
            showAlert('Could not load dataset', err.message, 'error');
            return
        end
        if ~activateDataset(candidate)
            src.Value = event.PreviousValue;
        end
    end

%% ========================================================================
%  10. CUSTOM CSV LOADING CALLBACK
%  ========================================================================

    function onLoadCSV(~, ~)
        [fileName, folder] = uigetfile( ...
            {'*.csv;*.txt', 'CSV files (*.csv, *.txt)'; '*.*', 'All files (*.*)'}, ...
            'Select a CSV file with columns t, noisy (optional: clean)', ...
            [state.lastFolder filesep]);
        figure(fig);                         % bring the app back to the front
        if isequal(fileName, 0)
            return                           % cancelled: change nothing, no error
        end
        loadCustomFile(fullfile(folder, fileName));
    end

    function ok = loadCustomFile(filePath)
        % Import a user CSV. On any problem the previous dataset stays active.
        ok = false;
        meta = CUSTOM_META;
        [~, baseName, ext] = fileparts(filePath);
        meta.label = ['Custom: ' baseName ext];
        try
            candidate = loadDataset(filePath, meta);
        catch err
            showAlert('Could not load CSV file', err.message, 'error');
            return
        end
        if ~activateDataset(candidate)
            return
        end
        state.customData = candidate;
        state.lastFolder = fileparts(filePath);
        % Show the file in the dropdown so the user can switch back to it.
        set(datasetDropDown, ...
            'Items',     [{BUILTIN.label}, {meta.label}], ...
            'ItemsData', [{BUILTIN.key},   {'custom'}], ...
            'Value',     'custom');
        ok = true;
    end

%% ========================================================================
%  11. VISIBILITY CALLBACKS
%  ========================================================================

    function onVisibilityChanged(src, ~)
        % Only shows/hides existing lines: no filtering and no file reading.
        if isequal(src, cleanCheck)
            state.showCleanPref = cleanCheck.Value;
        end
        applyVisibility();
    end

    function applyVisibility()
        hasData = ~isempty(state.data);
        flags = [hasData && noisyCheck.Value, ...
                 hasData && state.data.hasClean && cleanCheck.Value, ...
                 hasData && maCheck.Value, ...
                 hasData && emaCheck.Value];
        allLines = [noisyLine, cleanLine, maLine, emaLine];
        for k = 1:numel(allLines)
            allLines(k).Visible = onOff(flags(k));
        end
        refreshLegend(allLines(flags));
    end

    function refreshLegend(shownLines)
        % The legend lists only the lines that are currently visible.
        if isempty(shownLines)
            legend(ax, 'off');
        else
            legend(ax, shownLines, 'Location', 'northoutside', 'Orientation', 'horizontal', ...
                'Box', 'off', 'Interpreter', 'none', 'FontSize', 11, 'AutoUpdate', 'off');
        end
    end

%% ========================================================================
%  12. ALPHA MATCHING CALLBACK
%  ========================================================================

    function onMatchAlpha(~, ~)
        % alpha = 2/(N+1) gives the EMA the same average delay, (N-1)/2
        % samples, as an N-point MA. Then the two can be compared fairly.
        applyAlpha(clampValue(2 / (state.N + 1), ALPHA_LIMITS));
        alphaSlider.Value = state.alpha;
        alphaField.Value  = state.alpha;
    end

%% ========================================================================
%  13. ZOOM CALLBACK
%  ========================================================================

    function onZoomChanged(~, ~)
        % Only the axis limits change: no filtering, no data reload.
        applyXLimits();
        updatePlotTitle();
    end

    function applyXLimits()
        if isempty(state.data)
            return
        end
        if isZoomActive()
            ax.XLim = ZOOM_XLIM;
        else
            ax.XLim = [state.data.t(1), state.data.t(end)];   % full dataset range
        end
    end

    function tf = isZoomActive()
        tf = ~isempty(state.data) && state.data.zoomable && zoomButton.Value;
    end

%% ========================================================================
%  14. ERROR HANDLING AND UTILITY FUNCTIONS (nested part)
%  ========================================================================

    function showAlert(titleText, message, icon)
        % Show a readable message instead of crashing. While an alert with the
        % same title is still open (e.g. a slider fires many events in a row),
        % don't stack more copies on top of it.
        alertLog{end+1} = message;
        if ~isvalid(fig)
            return
        end
        if alertIsOpen && strcmp(titleText, lastAlertTitle)
            return
        end
        alertIsOpen    = true;
        lastAlertTitle = titleText;
        uialert(fig, message, titleText, 'Icon', icon, 'CloseFcn', @onAlertClosed);
    end

    function onAlertClosed(~, ~)
        alertIsOpen = false;
    end

    function s = getState()
        s = state;
    end

    function entries = getAlertLog()
        entries = alertLog;
    end

end   % ===================== end of main function filterApp =====================


%% ========================================================================
%  LOCAL HELPER FUNCTIONS (stateless: everything comes in as arguments)
%  ========================================================================

% ---- 5. Dataset loading and validation ------------------------------------

function data = loadDataset(filePath, meta)
%LOADDATASET  Read a CSV file into a validated dataset struct.
%   Returns t, noisy, clean and hasClean from the file, plus the display
%   settings in META (labels, units, zoom support). Any problem throws an
%   error whose message is written for the user.
    [~, baseName, ext] = fileparts(filePath);
    fileLabel = [baseName ext];

    if ~isfile(filePath)
        error('filterApp:fileNotFound', 'The file was not found:\n%s', filePath);
    end

    % Catch empty and header-only files early, with a clear message.
    try
        rawText = fileread(filePath);
    catch err
        error('filterApp:readFailed', 'Could not open "%s":\n%s', fileLabel, err.message);
    end
    textLines = strtrim(splitlines(string(rawText)));
    textLines = textLines(strlength(textLines) > 0);
    if isempty(textLines)
        error('filterApp:emptyData', '"%s" is empty.', fileLabel);
    elseif numel(textLines) < 2
        error('filterApp:emptyData', '"%s" has a header line but no data rows.', fileLabel);
    end

    % Line 1 is always the header (t, clean, noisy). The rest is data.
    try
        tbl = readtable(filePath, 'FileType', 'text', 'NumHeaderLines', 0, ...
            'ReadVariableNames', true, 'VariableNamingRule', 'preserve');
    catch err
        error('filterApp:readFailed', ...
            'Could not read "%s" as a CSV file.\n\nDetails: %s', fileLabel, err.message);
    end

    data = validateDataset(tbl, fileLabel);

    data.key       = meta.key;
    data.label     = meta.label;
    data.fileName  = fileLabel;
    data.filePath  = filePath;
    data.xLabel    = meta.xLabel;
    data.yLabel    = meta.yLabel;
    data.timeUnit  = meta.timeUnit;
    data.valueUnit = meta.valueUnit;
    data.zoomable  = meta.zoomable;
    data.dt        = median(diff(data.t));      % typical sample spacing (delay in time units)
end

function sig = validateDataset(tbl, fileLabel)
%VALIDATEDATASET  Check the columns and return finite double column vectors.
%   Required: t, noisy. Optional: clean. Header names are matched ignoring
%   upper/lower case and surrounding spaces. Extra columns are ignored.
    if ~istable(tbl) || height(tbl) == 0
        error('filterApp:emptyData', '"%s" contains no data rows.', fileLabel);
    end

    names      = tbl.Properties.VariableNames;
    normalized = lower(strtrim(strrep(names, char(65279), '')));   % also drop a UTF-8 BOM
    tName      = findColumn(names, normalized, 't');
    noisyName  = findColumn(names, normalized, 'noisy');
    cleanName  = findColumn(names, normalized, 'clean');

    absent = {};
    if isempty(tName),     absent{end+1} = 't';     end
    if isempty(noisyName), absent{end+1} = 'noisy'; end
    if ~isempty(absent)
        error('filterApp:missingColumns', ...
            ['"%s" is missing the required column(s): %s\n\n' ...
             'Required columns: t, noisy   (optional: clean)\n' ...
             'Columns found: %s'], ...
            fileLabel, strjoin(absent, ', '), strjoin(names, ', '));
    end

    sig.t     = numericColumn(tbl, tName,     't',     fileLabel);
    sig.noisy = numericColumn(tbl, noisyName, 'noisy', fileLabel);

    % "clean" is optional. A completely blank clean column counts as no column.
    sig.clean    = [];
    sig.hasClean = false;
    if ~isempty(cleanName) && ~isBlankColumn(tbl.(cleanName))
        sig.clean    = numericColumn(tbl, cleanName, 'clean', fileLabel);
        sig.hasClean = true;
    end

    if numel(sig.t) < 2
        error('filterApp:emptyData', ...
            '"%s" needs at least 2 data rows to plot and filter (found %d).', ...
            fileLabel, numel(sig.t));
    end
    stepBack = find(diff(sig.t) <= 0, 1);
    if ~isempty(stepBack)
        error('filterApp:badTime', ...
            ['Column "t" in "%s" must be strictly increasing (the filters are causal, ' ...
             'so sample order matters).\nData row %d (t = %g) is not later than ' ...
             'data row %d (t = %g).'], ...
            fileLabel, stepBack + 1, sig.t(stepBack + 1), stepBack, sig.t(stepBack));
    end
end

function name = findColumn(names, normalized, wanted)
    idx = find(strcmp(normalized, wanted), 1);
    if isempty(idx)
        name = '';
    else
        name = names{idx};
    end
end

function v = numericColumn(tbl, varName, label, fileLabel)
%NUMERICCOLUMN  Extract one table column as a finite double COLUMN vector.
    v = tbl.(varName);
    if ~isnumeric(v) || ~isreal(v)
        error('filterApp:nonNumeric', ...
            ['Column "%s" in "%s" contains non-numeric values (for example text).\n' ...
             'All values must be numbers.'], label, fileLabel);
    end
    v = double(v(:));
    badRows = find(~isfinite(v));
    if ~isempty(badRows)
        rowList = sprintf('%d, ', badRows(1:min(5, end)));
        error('filterApp:nonFinite', ...
            ['Column "%s" in "%s" has %d missing, non-numeric, NaN or infinite value(s).\n' ...
             'First problem data row(s): %s\nAll values must be finite numbers.'], ...
            label, fileLabel, numel(badRows), rowList(1:end-2));
    end
end

function tf = isBlankColumn(v)
%ISBLANKCOLUMN  True if a column holds no values at all (every cell empty).
    if isnumeric(v)
        tf = all(isnan(double(v(:))));
    else
        try
            s  = string(v(:));
            tf = all(ismissing(s) | strlength(strtrim(s)) == 0);
        catch
            tf = false;
        end
    end
end

% ---- 6. Filter calculation (calls Teammate A's functions) -----------------

function maSignal = computeMA(noisy, N)
%COMPUTEMA  Call movingAvg through the shared interface and check its output.
    callText = sprintf('movingAvg(noisy, %d)', N);
    try
        maSignal = movingAvg(noisy, N);
    catch err
        error('filterApp:filterFailed', '%s', describeFilterError('movingAvg', callText, err));
    end
    checkFilterOutput(maSignal, noisy, callText);
end

function emaSignal = computeEMA(noisy, alpha)
%COMPUTEEMA  Call expMovingAvg through the shared interface and check its output.
    callText = sprintf('expMovingAvg(noisy, %.4g)', alpha);
    try
        emaSignal = expMovingAvg(noisy, alpha);
    catch err
        error('filterApp:filterFailed', '%s', describeFilterError('expMovingAvg', callText, err));
    end
    checkFilterOutput(emaSignal, noisy, callText);
end

function msg = describeFilterError(functionName, callText, err)
    if strcmp(err.identifier, 'MATLAB:UndefinedFunction') && contains(err.message, functionName)
        msg = sprintf(['%s.m was not found.\n\nPut %s.m (Teammate A''s file) in the ' ...
                       'same folder as filterApp.m.'], functionName, functionName);
    else
        msg = sprintf('%s failed:\n\n%s', callText, err.message);
    end
end

function checkFilterOutput(y, x, callText)
%CHECKFILTEROUTPUT  Enforce the shared contract: same-length real column vector.
    if ~isnumeric(y) || ~isreal(y)
        error('filterApp:badFilterOutput', ...
            '%s must return a real numeric column vector.', callText);
    end
    if ~iscolumn(y) || numel(y) ~= numel(x)
        error('filterApp:badFilterOutput', ...
            ['%s returned an array of size %s.\nThe shared contract requires a ' ...
             '%d-by-1 column vector (same length as the input).'], ...
            callText, mat2str(size(y)), numel(x));
    end
    if any(~isfinite(y))
        error('filterApp:badFilterOutput', '%s returned NaN or Inf values.', callText);
    end
end

% ---- 7. RMSE and display formatting --------------------------------------

function r = computeRMSE(filtered, clean)
%COMPUTERMSE  RMSE = sqrt(mean((filtered - clean).^2))
    r = sqrt(mean((filtered - clean).^2));
end

function [winner, detail, color] = compareRMSE(maRMSE, emaRMSE, style)
    tolerance = 1e-12 * max([1, maRMSE, emaRMSE]);
    if abs(maRMSE - emaRMSE) <= tolerance
        winner = 'Tie';
        detail = 'Both filters have the same RMSE.';
        color  = style.text;
    elseif maRMSE < emaRMSE
        winner = 'MA';
        detail = sprintf('%.1f%% lower RMSE than EMA', 100 * (emaRMSE - maRMSE) / emaRMSE);
        color  = style.ma;
    else
        winner = 'EMA';
        detail = sprintf('%.1f%% lower RMSE than MA', 100 * (maRMSE - emaRMSE) / maRMSE);
        color  = style.ema;
    end
end

function txt = formatDelay(samples, data)
    txt = sprintf('%.1f samples', samples);
    if ~isempty(data) && ~isempty(data.timeUnit) && isfinite(data.dt)
        txt = sprintf('%s (%.3g %s)', txt, samples * data.dt, data.timeUnit);
    end
end

function txt = formatWithUnit(value, unit)
    if isempty(unit)
        txt = sprintf('%.4f', value);
    else
        txt = sprintf('%.4f %s', value, unit);
    end
end

function setPlotTitle(ax, mainText, subText)
    if isprop(ax, 'Subtitle')               % R2020b+ axes have a separate subtitle
        ax.Title.String    = mainText;
        ax.Subtitle.String = subText;
    else
        ax.Title.String = {mainText, subText};
    end
end

% ---- 14. Layout helpers and small utilities -------------------------------

function sectionGrid = createSection(parent, row, titleText, rowHeights, columnWidths, style)
%CREATESECTION  Titled white panel in row ROW of PARENT, with an inner grid.
    panel = uipanel(parent, 'Title', titleText, 'FontSize', 13, 'FontWeight', 'bold', ...
        'ForegroundColor', style.sectionTitle, 'BackgroundColor', style.panelBg);
    placeInGrid(panel, row, 1);
    sectionGrid = uigridlayout(panel, [numel(rowHeights), numel(columnWidths)]);
    sectionGrid.RowHeight     = rowHeights;
    sectionGrid.ColumnWidth   = columnWidths;
    sectionGrid.Padding       = [10 8 10 8];
    sectionGrid.RowSpacing    = 6;
    sectionGrid.ColumnSpacing = 8;
    setIfSupported(sectionGrid, 'BackgroundColor', style.panelBg);
end

function card = createCard(parent, column, captionText, accentColor, style)
%CREATECARD  Metric tile: a caption, a large value and a detail line.
    panel = uipanel(parent, 'BorderType', 'line', 'BackgroundColor', style.cardBg);
    placeInGrid(panel, 1, column);
    tileGrid = uigridlayout(panel, [3 1]);
    tileGrid.RowHeight  = {16, '1x', 30};
    tileGrid.Padding    = [10 6 10 6];
    tileGrid.RowSpacing = 2;
    setIfSupported(tileGrid, 'BackgroundColor', style.cardBg);

    card.caption = uilabel(tileGrid, 'Text', captionText, 'FontSize', 11, ...
        'FontWeight', 'bold', 'FontColor', style.muted);
    card.value   = uilabel(tileGrid, 'Text', '-', 'FontSize', 20, ...
        'FontWeight', 'bold', 'FontColor', accentColor);
    card.sub     = uilabel(tileGrid, 'Text', '', 'FontSize', 11, ...
        'FontColor', style.muted, 'VerticalAlignment', 'top');
    placeInGrid(card.caption, 1, 1);
    placeInGrid(card.value,   2, 1);
    placeInGrid(card.sub,     3, 1);
    setIfSupported(card.value, 'WordWrap', 'on');
    setIfSupported(card.sub,   'WordWrap', 'on');
end

function placeInGrid(component, row, column)
    component.Layout.Row    = row;
    component.Layout.Column = column;
end

function setIfSupported(component, propertyName, value)
%SETIFSUPPORTED  Set an optional property only if this MATLAB release has it.
%   Keeps the app compatible with R2021b while using newer features
%   (e.g. slider 'Step') when they are available.
    if isprop(component, propertyName)
        component.(propertyName) = value;
    end
end

function ensureFolderOnPath(folder)
    if ~any(strcmpi(strsplit(path, pathsep), folder))
        addpath(folder);
    end
end

function s = onOff(tf)
    if tf
        s = 'on';
    else
        s = 'off';
    end
end

function v = clampValue(v, limits)
    v = min(max(v, limits(1)), limits(2));
end

function tf = isValidN(value, limits)
    tf = isnumeric(value) && isscalar(value) && isfinite(value) && ...
         value == round(value) && value >= limits(1) && value <= limits(2);
end

function tf = isValidAlpha(value, limits)
    tf = isnumeric(value) && isscalar(value) && isfinite(value) && ...
         value >= limits(1) && value <= limits(2);
end
