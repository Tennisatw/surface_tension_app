classdef surface_tension_app < matlab.apps.AppBase
    % Properties
    properties (Access = public)
        % Main UI components
        UIFigure                     matlab.ui.Figure
        TabGroup                     matlab.ui.container.TabGroup

        TitleTab                     matlab.ui.container.Tab
        TitleImage                   matlab.ui.control.Image

        TheoryTab                    matlab.ui.container.Tab
        TheoryImage                  matlab.ui.control.Image

        TutorialTab                  matlab.ui.container.Tab
        TutorialImage                matlab.ui.control.Image
        TutorialTextArea             matlab.ui.control.TextArea

        ReferenceTab                 matlab.ui.container.Tab
        ReferenceTable               matlab.ui.control.Table
        referenceNoteLabel          matlab.ui.control.Label
        SearchField                  matlab.ui.control.EditField
        SearchButton                 matlab.ui.control.Button
        SearchResetButton            matlab.ui.control.Button

        IFTCalculatorTab             matlab.ui.container.Tab
        NeedlelengthmmEditField      matlab.ui.control.NumericEditField
        NeedlelengthmmEditFieldLabel matlab.ui.control.Label
        kgm3EditField                matlab.ui.control.NumericEditField
        kgm3EditFieldLabel           matlab.ui.control.Label
        TempEditField                matlab.ui.control.NumericEditField
        TempEditFieldLabel           matlab.ui.control.Label
        NeedleSlider                 matlab.ui.control.Slider
        kgm3Slider                   matlab.ui.control.Slider
        TempSlider                   matlab.ui.control.Slider
        AlgorithmDropDown            matlab.ui.control.DropDown

        UIAxes                       matlab.ui.control.UIAxes
        UIAxes_2                     matlab.ui.control.UIAxes

        OutputLabel                  matlab.ui.control.Label
        InstructionsLabel            matlab.ui.control.Label
        OutputHTML                   matlab.ui.control.HTML
        InstructionsHTML             matlab.ui.control.HTML
        LoadButton                   matlab.ui.control.Button
        CropProcessButton            matlab.ui.control.Button
        SaveButton                   matlab.ui.control.Button
        ResetButton                  matlab.ui.control.Button
        ExitButton                   matlab.ui.control.Button
    end

    properties (Constant, Access = private)
        % Default parameter values
        DefaultParameters = struct( ...
            'needleSize', 0.711, ...
            'denDiff', 130, ...
            'temp', 20, ...
            'algorithm', "DRSF");
        ButtonStyle = struct( ...
            'FontSize', 18, ...
            'FontName', 'Segoe UI', ...
            'BackgroundColor', [0 0.45 0.36], ...
            'FontColor', [1 1 1]);
        AlgorithmConfig = struct( ...
            'DRSF', struct( ...
                'processor', @surface_tension_app.processDRSF, ...
                'resultFormatter', @surface_tension_app.formatDRSFResult, ...
                'tableBuilder', @surface_tension_app.buildDRSFTable), ...
            'ADSA', struct( ...
                'processor', @surface_tension_app.processADSA, ...
                'resultFormatter', @surface_tension_app.formatADSAReturn, ...
                'tableBuilder', @surface_tension_app.buildADSATable), ...
            'ADSA_DFO', struct( ...
                'processor', @surface_tension_app.processADSADFO, ...
                'resultFormatter', @surface_tension_app.formatADSADFOReturn, ...
                'tableBuilder', @surface_tension_app.buildADSADFOTable));
    end

    properties (Access = private)
        % State variables
        OriginalImage
        CurrentParameters struct
        AllResults
        ImageIndex
        ImageFiles
        ReferenceRaw
        ReferenceFormatted
    end

    methods (Access = private)
        % Helper functions
        function Par = SetParameters(app, ~)
            Par = app.DefaultParameters;
        end

        function showError(app, message)
            app.OutputLabel.Text = '';
            uialert(app.UIFigure, sprintf('%s\n\nPlease try again.', message), 'Error', 'Icon', 'error');
        end

        function config = getAlgorithmConfig(app, algorithm)
            key = matlab.lang.makeValidName(char(string(algorithm)));
            if ~isfield(app.AlgorithmConfig, key)
                app.showError(sprintf('Unknown algorithm selection: %s', string(algorithm)));
                config = [];
                return;
            end
            config = app.AlgorithmConfig.(key);
        end

        function [rectout, img] = imgProcess(app, titleText)
            try
                if isempty(app.OriginalImage)
                    app.showError('No image loaded. Please load an image before cropping.');
                    rectout = [];
                    img = [];
                    return;
                end
                hFig = figure('Visible', 'off', 'Name', titleText, 'NumberTitle', 'off');
                uicontrol('Style','text', ...
                    'Parent', hFig, ...
                    'Units','normalized', ...
                    'Position',[0 0.95 0.05 0.05], ...
                    'FontSize',16, ...
                    'FontWeight','bold');
                imshow(app.OriginalImage);
                set(hFig, 'Visible', 'on');

                [crop, rectout] = imcrop(app.OriginalImage);
                close(hFig);

                if isempty(crop) || any(rectout <= 0) || rectout(3) < 10 || rectout(4) < 10
                    app.showError('Invalid crop region. Please select a larger area.');
                    rectout = [];
                    img = [];
                    return;
                end

                gray_img = rgb2gray(crop);
                img = edge(gray_img, 'Canny', [0 0.3]);
            catch ME
                app.showError(sprintf('Error in image processing: %s', ME.message));
                rectout = [];
                img = [];
                return;
            end
        end

        function TheoryChanged(app, step)
            app.TheoryImage.ImageSource = sprintf('assets/theory%d.png', step);
        end

        function TutorialStepChanged(app, step)
            steps = {
                {'Step 1: Set Parameters', '', ...
                'Under the "IFT Calculator" tab, set the needle tip diameter (default: 0.711 mm) using the edit field or knob.', '', ...
                'Enter the density difference (Δρ) in kg/m³ based on your fluid pair (e.g., 130 for water-toluene).', '', ...
                'Adjust the temperature (°C) to match your lab conditions (default: 20°C).', '', ...
                'Use the dropdown to select a fitting algorithm: ', '', ...
                '    DRSF = Diameter–Ratio Shape Factor; ', '', ...
                '    ADSA = Axisymmetric Drop Shape Analysis; ', '', ...
                '    ADSA-DFO = Axisymmetric Drop Shape Analysis with Derivative-Free Optimization.'}
                {'Step 2: Load Image', '', ...
                'Click "Load Image" to select the droplet image (.jpg, .png, .bmp).', '', ...
                'The image should appear in both axes.'}
                {'Step 3: Crop Droplet', '', ...
                'Click "Crop & Process" to start. A window opens showing the current image.', '', ...
                'Left-click and drag around the droplet, then right-click inside the blue selection box and select "Crop Image".', '', ...
                'The app detects the droplet edge, fits a circle, and calculates related parameters.'}
                {'Step 4: Crop Needle', '', ...
                'After cropping the droplet, crop the needle in the next prompt.', '', ...
                'Left-click and drag around the needle, then right-click inside the blue selection box and select "Crop Image".', '', ...
                'This calibrates pixel-to-mm conversion.', '', ...
                'If a wrong chop is made, click "Reset" to start over.'}
                {'Step 5: Save Results', '', ...
                'Now, you can view results in the output area: γ (mN/m) and pix/mm.', '', ...
                'Click "Save Report" to export the results as a .csv or .xlsx file.'}
                };
            app.TutorialTextArea.Value = steps{step};
            app.TutorialImage.ImageSource = sprintf('assets/tutorial%d.png', step);
        end

        % Callbacks that handle component events
        function SearchButtonPushed(app, ~)

            q = strtrim(app.SearchField.Value);
            if isempty(q)
                app.ReferenceTable.Data = app.ReferenceFormatted;
                return;
            end
            qlower = lower(q);
            firstColumn = lower(string(app.ReferenceRaw(:,1)));
            mask = contains(firstColumn, qlower);
            app.ReferenceTable.Data = app.ReferenceFormatted(mask,:);
        end

        function SearchResetButtonPushed(app, ~)
            app.SearchField.Value = '';
            app.ReferenceTable.Data = app.ReferenceFormatted;
        end

        function RefTableSelection(app, event)
            ind = event.Selection;
            if isempty(ind), return; end
            dendiff = str2double(app.ReferenceTable.Data{ind(1),3});
            app.kgm3EditField.Value = dendiff;
            app.CurrentParameters.denDiff = dendiff;
        end

        function AlgorithmDropDownValueChanged(app, ~)
            app.CurrentParameters.algorithm = string(app.AlgorithmDropDown.Value);
            % Changing algorithm invalidates existing results
            if ~isempty(app.AllResults)
                app.AllResults = {};
                app.OutputLabel.Text = '&ensp;&ensp;Algorithm changed. Please process images again before saving.';
            end
        end

        function NeedlelengthmmEditFieldValueChanged(app, ~)
            app.CurrentParameters.needleSize = app.NeedlelengthmmEditField.Value;
            app.NeedleSlider.Value = app.NeedlelengthmmEditField.Value;
        end

        function NeedleSliderChanged(app, ~)
            app.CurrentParameters.needleSize = app.NeedleSlider.Value;
            app.NeedlelengthmmEditField.Value = app.NeedleSlider.Value;
        end

        function kgm3EditFieldValueChanged(app, ~)
            app.CurrentParameters.denDiff = app.kgm3EditField.Value;
            app.kgm3Slider.Value = app.kgm3EditField.Value;
        end

        function kgm3SliderChanged(app, ~)
            app.CurrentParameters.denDiff = app.kgm3Slider.Value;
            app.kgm3EditField.Value = app.kgm3Slider.Value;
        end

        function TempEditFieldValueChanged(app, ~)
            app.CurrentParameters.temp = app.TempEditField.Value;
            app.TempSlider.Value = app.TempEditField.Value;
        end
        
        function TempSliderChanged(app, ~)
            app.CurrentParameters.temp = app.TempSlider.Value;
            app.TempEditField.Value = app.TempSlider.Value;
        end

        function LoadButtonPushed(app, ~)
            try
                app.OutputLabel.Text = '&ensp;&ensp;Processing... Please wait.';
                drawnow;
                [FileNames, PathName] = uigetfile({'*.jpg;*.png;*.bmp', 'Image Files (*.jpg, *.png, *.bmp)'}, ...
                    'Select Droplet Images', 'MultiSelect', 'on');
                if isequal(FileNames, 0)
                    app.OutputLabel.Text = '';
                    return;
                end
                if ischar(FileNames)
                    FileNames = {FileNames};
                end

                app.ImageIndex = 1;
                app.ImageFiles = fullfile(PathName, FileNames);
                app.OriginalImage = imread(app.ImageFiles{app.ImageIndex});
                imagesc(app.UIAxes, app.OriginalImage);
                imagesc(app.UIAxes_2, app.OriginalImage);
                app.InstructionsLabel.Text = sprintf('&ensp;&ensp;Crop image %d of %d...', app.ImageIndex, length(app.ImageFiles));
                app.OutputLabel.Text = sprintf('&ensp;&ensp;Loaded %d image(s). Crop and process each one.', length(FileNames));
            catch ME
                app.showError(sprintf('Load error: %s', ME.message));
            end
            drawnow;
        end

        function CropAndProcessPushed(app, ~)
            try
                cla(app.UIAxes);
                cla(app.UIAxes_2);
                imagesc(app.UIAxes, app.OriginalImage);
                imagesc(app.UIAxes_2, app.OriginalImage);
                delete(findobj(app.UIAxes_2, 'Type', 'Legend'));
                hold(app.UIAxes, 'on');
                hold(app.UIAxes_2, 'on');

                [rectout_drop, procImgBub] = imgProcess(app, 'Please Crop the Droplet');
                if isempty(procImgBub)
                    return;
                end
                [rectout_ned, procImgNed] = imgProcess(app, 'Please Crop the Needle');
                if isempty(procImgNed)
                    return;
                end
                cfg = app.getAlgorithmConfig(app.CurrentParameters.algorithm);
                if isempty(cfg)
                    return;
                end
                processor = cfg.processor;
                resultData = processor(app, app.CurrentParameters, procImgBub, rectout_drop, procImgNed, rectout_ned);
                resultData = surface_tension_app.attachAlgorithm(resultData, app.CurrentParameters.algorithm);
                app.AllResults{end+1} = resultData;
                updateResults(app);

                if app.ImageIndex < length(app.ImageFiles)
                    app.ImageIndex = app.ImageIndex + 1;
                    app.OriginalImage = imread(app.ImageFiles{app.ImageIndex});
                    app.InstructionsLabel.Text = sprintf('&ensp;&ensp;Crop image %d of %d...', app.ImageIndex, length(app.ImageFiles));
                else
                    app.InstructionsLabel.Text = {'&ensp;&ensp;All images processed. Review results.', ...
                        '&ensp;&ensp;Pixel coordinates are used for droplet shape analysis.', ...
                        '&ensp;&ensp;Scale conversion to mm is shown in results.'};
                end
            catch ME
                app.showError(sprintf('Crop & process error: %s', ME.message));
            end
            drawnow;
        end

        function updateResults(app)
            try
                app.OutputLabel.Text = '';
                if isempty(app.AllResults)
                    app.OutputLabel.Text = '&ensp;&ensp;No results yet.';
                    return;
                end
                cfg = app.getAlgorithmConfig(app.CurrentParameters.algorithm);
                if isempty(cfg)
                    return;
                end
                lastResult = app.AllResults{end};
                formatter = cfg.resultFormatter;
                output = formatter(app, lastResult);
                app.OutputLabel.Text = output;
            catch ME
                app.showError(sprintf('Update results error: %s', ME.message));
            end
            drawnow;
        end

        function SaveButtonPushed(app, ~)
            try
                if isempty(app.AllResults)
                    uialert(app.UIFigure, 'No results to save.', 'Warning');
                    return;
                end
                [file, path] = uiputfile( ...
                    {'*.xlsx','Excel Workbook (*.xlsx)'; '*.csv','CSV (*.csv)'}, ...
                    'Save Results As', 'results.xlsx');
                if isequal(file,0), return; end
                outFile = fullfile(path, file);

                cfg = app.getAlgorithmConfig(app.CurrentParameters.algorithm);
                if isempty(cfg)
                    return;
                end
                tableBuilder = cfg.tableBuilder;
                T = tableBuilder(app, app.AllResults);
                if isempty(T)
                    app.showError('No results available to save for the selected algorithm.');
                    return;
                end

                T2 = table(app.CurrentParameters.needleSize, app.CurrentParameters.denDiff, ...
                    app.CurrentParameters.temp, string(app.CurrentParameters.algorithm), ...
                    'VariableNames', {'needle_size mm', 'density_difference kg/m3', 'temperature °C', 'Algorithm'});

                if endsWith(outFile, '.csv', 'IgnoreCase', true)
                    fid = fopen(outFile, 'w');
                    fprintf(fid, 'Interfacial Tension Lab Report\n%s\n\nGlobal Parameters:', string(datetime('now')));
                    fclose(fid);
                    writetable(T2, outFile, 'WriteVariableNames', true, 'WriteMode', 'Append');
                    fid = fopen(outFile, 'a');
                    fprintf(fid, '\nIndividual Measurements:');
                    fclose(fid);
                    writetable(T, outFile, 'WriteVariableNames', true, 'WriteMode', 'Append');

                else
                    writematrix('Interfacial Tension Lab Report', outFile, 'Sheet', 'Measurements', 'Range', 'A1');
                    writematrix(string(datetime('now')), outFile, 'Sheet', 'Measurements', 'Range', 'A2');
                    writematrix('Global Parameters:', outFile, 'Sheet', 'Measurements', 'Range', 'A4');
                    writetable(T2, outFile, 'Sheet', 'Measurements', 'Range', 'A5');
                    writematrix('Individual Measurements:', outFile, 'Sheet', 'Measurements', 'Range', 'A7');
                    writetable(T, outFile, 'Sheet', 'Measurements', 'Range', 'A8');
                end
                app.OutputLabel.Text = [app.OutputLabel.Text ...
                    sprintf('\n&ensp;&ensp;Results saved to %s', outFile)];
            catch ME
                app.showError(sprintf('Save error: %s', ME.message));
            end
            drawnow;
        end

        function ResetButtonPushed(app, ~)
            try
                cla(app.UIAxes);
                cla(app.UIAxes_2);
                app.OriginalImage = [];
                app.CurrentParameters = SetParameters(app, struct());
                app.AllResults = {};
                app.ImageIndex = 1;
                app.ImageFiles = {};
                app.NeedlelengthmmEditField.Value = 0.711;
                app.TempEditField.Value = 20;
                app.kgm3EditField.Value = 130;
                app.AlgorithmDropDown.Value = 'DRSF';
                % app.NeedleKnob.Value = 0.711;
                app.InstructionsLabel.Text = {''};
                app.OutputLabel.Text = '';
            catch ME
                app.showError(sprintf('Reset error: %s', ME.message));
            end
            drawnow;
        end

        function ExitButtonPushed(app, ~)
            try
                if strcmpi(questdlg('Exit?', 'Confirm', 'Yes', 'No', 'No'), 'Yes')
                    delete(app);
                end
            catch ME
                app.showError(sprintf('Exit error: %s', ME.message));
            end
            drawnow;
        end

        % Component creation
        function createComponents(app)
            % Create UIFigure
            app.UIFigure = uifigure('Visible', 'off');
            app.UIFigure.WindowState = 'maximized';
            % screenSize = get(0, 'ScreenSize');  % [left bottom width height]
            % left = screenSize(3) / 6;
            % bottom = screenSize(4) / 6;
            % app.UIFigure.Position = [left bottom screenSize(3)/1.5 screenSize(4)/1.5];
            app.UIFigure.Name = 'Interfacial Tension Lab';
            app.UIFigure.Color = [0.97 0.97 0.97];

            % Create TabGroup
            mainGrid = uigridlayout(app.UIFigure);
            btnStyle = app.ButtonStyle;
            panelColor = [0.95 0.95 0.95];
            cardColor = [0.97 0.97 0.97];
            mainGrid.RowHeight = {'1x'};
            mainGrid.ColumnWidth = {'1x'};
            app.TabGroup = uitabgroup(mainGrid);
            app.TabGroup.Layout.Row = 1;
            app.TabGroup.Layout.Column = 1;

            % Title Tab
            app.TitleTab = uitab(app.TabGroup);
            app.TitleTab.Title = 'Interfacial Tension Calculator';
            titleGrid = uigridlayout(app.TitleTab);
            titleGrid.RowHeight = {'1x'};
            titleGrid.ColumnWidth = {'1x'};
            titleGrid.Padding = [40 40 40 40];
            titleGrid.BackgroundColor = panelColor;

            app.TitleImage = uiimage(titleGrid);
            app.TitleImage.Layout.Row = 1;
            app.TitleImage.Layout.Column = 1;
            app.TitleImage.ScaleMethod = 'fit';
            app.TitleImage.ImageSource = 'assets/title.png';

            % Theory Tab
            app.TheoryTab = uitab(app.TabGroup);
            app.TheoryTab.Title = 'IFT Theory';

            theoryGrid = uigridlayout(app.TheoryTab);
            theoryGrid.RowHeight = {'1x'};
            theoryGrid.ColumnWidth = {'6x', '1x'};
            theoryGrid.Padding = [20 20 20 20];
            theoryGrid.BackgroundColor = panelColor;

            app.TheoryImage = uiimage(theoryGrid);
            app.TheoryImage.Layout.Row = 1;
            app.TheoryImage.Layout.Column = 1;
            app.TheoryImage.ScaleMethod = 'fit';
            app.TheoryImage.ImageSource = 'assets/theory1.png';

            theoryButtonGrid = uigridlayout(theoryGrid);
            theoryButtonGrid.Layout.Row = 1;
            theoryButtonGrid.Layout.Column = 2;
            theoryButtonGrid.RowHeight = {'1x', '4x', '1x', '4x', '1x', '4x', '1x', '4x', '1x', '4x', '1x'};
            theoryButtonGrid.ColumnWidth = {'1x'};
            theoryButtonGrid.RowSpacing = 20;
            theoryButtonGrid.Padding = [10 10 10 10];
            theoryButtonGrid.BackgroundColor = panelColor;

            theoryButtonTexts = {
                'DRSF theory', ...
                'ADSA theory', ...
                'ADSA-DFO theory'};
            for i = 1:3
                btn = uibutton(theoryButtonGrid, 'push');
                btn.Text = theoryButtonTexts{i};
                btn.Layout.Row = 2*i+2;
                btn.Layout.Column = 1;
                btn.BackgroundColor = btnStyle.BackgroundColor;
                btn.FontColor = btnStyle.FontColor;
                btn.FontSize = btnStyle.FontSize;
                btn.FontName = btnStyle.FontName;
                btn.ButtonPushedFcn = @(btn, event) TheoryChanged(app, i);
            end

            % Tutorial Tab
            app.TutorialTab = uitab(app.TabGroup);
            app.TutorialTab.Title = 'Tutorial';

            tutorialGrid = uigridlayout(app.TutorialTab);
            tutorialGrid.RowHeight = {'1x', '1x'};
            tutorialGrid.ColumnWidth = {'4x', '1x'};
            tutorialGrid.Padding = [20 20 20 20];
            tutorialGrid.BackgroundColor = panelColor;

            app.TutorialImage = uiimage(tutorialGrid);
            app.TutorialImage.Layout.Row = 1;
            app.TutorialImage.Layout.Column = 1;
            app.TutorialImage.ScaleMethod = 'fit';
            app.TutorialImage.ImageSource = 'assets/tutorial1.png';

            app.TutorialTextArea = uitextarea(tutorialGrid);
            app.TutorialTextArea.Layout.Row = 2;
            app.TutorialTextArea.Layout.Column = 1;
            app.TutorialTextArea.FontSize = 18;
            app.TutorialTextArea.FontName = btnStyle.FontName;
            app.TutorialTextArea.Editable = 'off';
            app.TutorialTextArea.BackgroundColor = cardColor;
            app.TutorialTextArea.FontColor = [0 0 0];
            app.TutorialTextArea.Value = '';

            tutorialButtonGrid = uigridlayout(tutorialGrid);
            tutorialButtonGrid.Layout.Row = [1 2];
            tutorialButtonGrid.Layout.Column = 2;
            tutorialButtonGrid.RowHeight = {'1x', '4x', '1x', '4x', '1x', '4x', '1x', '4x', '1x', '4x', '1x'};
            tutorialButtonGrid.ColumnWidth = {'1x'};
            tutorialButtonGrid.RowSpacing = 20;
            tutorialButtonGrid.Padding = [10 10 10 10];
            tutorialButtonGrid.BackgroundColor = panelColor;

            buttonTexts = {
                'Step 1 Set Parameters', ...
                'Step 2 Load Image', ...
                'Step 3 Crop Droplet', ...
                'Step 4 Crop Needle', ...
                'Step 5 Save Results'};
            for i = 1:5
                btn = uibutton(tutorialButtonGrid, 'push');
                btn.Text = buttonTexts{i};
                btn.Layout.Row = 2*i;
                btn.Layout.Column = 1;
                btn.BackgroundColor = btnStyle.BackgroundColor;
                btn.FontColor = btnStyle.FontColor;
                btn.FontSize = btnStyle.FontSize;
                btn.FontName = btnStyle.FontName;
                btn.ButtonPushedFcn = @(btn, event) TutorialStepChanged(app, i);
            end

            % Reference Tab
            app.ReferenceRaw = {
                'Water-Air', 71.85, 1000, 20; 
                'Water-Toluene', 36.1, 130, 20; 
                'Ethanol-Air', 22.11, 789, 20;
                'Water-Benzene', 35, 121, 20;
                'Water-Hexane', 51, 338, 20;
                'Methanol-Air', 22.22, 791, 20;
                'Water-Chloroform', 32, 489, 20;
                'Acetone-Air', 23.02, 784, 20;
                'Toluene-Air', 27.76, 867, 20;
                'Benzene-Air', 28.23, 879, 20;
                'Hexane-Air', 18.06, 659, 20;
                'Chloroform-Air', 27.1, 1487, 20;
                'Water-n-Butanol', 1.8, 191, 20;
                'Water-Dichloromethane', 28.3, 326, 20;
                'Water-n-Hexanol', 6.8, 185, 20;
                'Water-Cyclohexane', 50.2, 221, 20;
                'Water-n-Octane', 50.8, 296, 20;
                'Water-Diethyl Ether', 10.7, 285, 20;
                'Water-n-Pentane', 49, 374, 20;
                'Water-n-Heptane', 50.2, 316, 20;
                'Water-n-Decane', 51.2, 270, 20;
                'Water-Carbon Tetrachloride', 45, 594, 20;
                'Water-Ethyl Acetate', 6.8, 197, 20;
                'Water-1-Butanol', 1.8, 191, 20;
                'Water-1-Pentanol', 4.4, 187, 20;
                'Water-Aniline', 5.8, 35, 20;
                };

            app.ReferenceTab = uitab(app.TabGroup);
            app.ReferenceTab.Title = 'Reference';

            referenceGrid = uigridlayout(app.ReferenceTab);
            referenceGrid.RowHeight = {'1x', '10x', '1x'};
            referenceGrid.ColumnWidth = {'1x'};
            referenceGrid.Padding = [25 30 25 30];
            referenceGrid.RowSpacing = 15;
            referenceGrid.BackgroundColor = panelColor;

            searchGrid = uigridlayout(referenceGrid);
            searchGrid.RowHeight = {'1x'};
            searchGrid.ColumnWidth = {'5x', '3x', '1x', '1x'};
            searchGrid.ColumnSpacing = 10;
            searchGrid.Padding = [0 0 0 0];
            searchGrid.BackgroundColor = panelColor;

            app.SearchField = uieditfield(searchGrid, 'text');
            app.SearchField.Layout.Row = 1;
            app.SearchField.Layout.Column = 2;
            app.SearchField.Value = '';
            app.SearchField.FontSize = 18;
            app.SearchField.FontName = btnStyle.FontName;
            app.SearchField.BackgroundColor = cardColor;

            app.SearchButton = uibutton(searchGrid, 'push');
            app.SearchButton.Text = 'Search';
            app.SearchButton.Layout.Row = 1;
            app.SearchButton.Layout.Column = 3;
            app.SearchButton.FontSize = btnStyle.FontSize;
            app.SearchButton.BackgroundColor = btnStyle.BackgroundColor;
            app.SearchButton.FontColor = btnStyle.FontColor;
            app.SearchButton.FontName = btnStyle.FontName;
            app.SearchButton.ButtonPushedFcn = createCallbackFcn(app, @SearchButtonPushed, true);

            app.SearchResetButton = uibutton(searchGrid, 'push');
            app.SearchResetButton.Text = 'Reset';
            app.SearchResetButton.Layout.Row = 1;
            app.SearchResetButton.Layout.Column = 4;
            app.SearchResetButton.FontSize = btnStyle.FontSize;
            app.SearchResetButton.BackgroundColor = btnStyle.BackgroundColor;
            app.SearchResetButton.FontColor = btnStyle.FontColor;
            app.SearchResetButton.FontName = btnStyle.FontName;
            app.SearchResetButton.ButtonPushedFcn = createCallbackFcn(app, @SearchResetButtonPushed, true);

            app.ReferenceTable = uitable(referenceGrid);
            app.ReferenceTable.Layout.Row = 2;
            app.ReferenceTable.Layout.Column = 1;
            app.ReferenceTable.ColumnName = {'Fluid Pair', 'γ (mN/m)', 'Δρ (kg/m^3)', 'Temp (C)'};
            % Format data to show 1 decimal place for numerical columns
            app.ReferenceFormatted = app.ReferenceRaw;
            for i = 1:size(app.ReferenceRaw, 1)
                app.ReferenceFormatted{i, 2} = sprintf('%.1f', app.ReferenceRaw{i, 2}); % γ (mN/m)
                app.ReferenceFormatted{i, 3} = sprintf('%.1f', app.ReferenceRaw{i, 3}); % Δρ (kg/m^3)
                app.ReferenceFormatted{i, 4} = sprintf('%.1f', app.ReferenceRaw{i, 4}); % Temp (C)
            end
            app.ReferenceTable.Data = app.ReferenceFormatted;
            app.ReferenceTable.SelectionType = 'row';
            app.ReferenceTable.BackgroundColor = cardColor;
            app.ReferenceTable.FontSize = 18;
            app.ReferenceTable.FontName = btnStyle.FontName;
            app.ReferenceTable.RowStriping = 'on';
            app.ReferenceTable.SelectionChangedFcn = createCallbackFcn(app, @RefTableSelection, true);

            app.referenceNoteLabel = uilabel(referenceGrid);
            app.referenceNoteLabel.Text = ...
            'The above data were collected from various published studies on different fluid-pair systems.';
            app.referenceNoteLabel.Layout.Row = 3;
            app.referenceNoteLabel.Layout.Column = 1;
            app.referenceNoteLabel.FontSize = 16;
            app.referenceNoteLabel.FontColor = [0 0 0];
            % app.referenceNoteLabel.FontWeight = 'bold';
            % app.referenceNoteLabel.HorizontalAlignment = 'center';
            app.referenceNoteLabel.FontName = btnStyle.FontName;

            % IFT Calculator Tab
            app.IFTCalculatorTab = uitab(app.TabGroup);
            app.IFTCalculatorTab.Title = 'IFT Calculator';
            IFTCalculatorGrid = uigridlayout(app.IFTCalculatorTab);
            IFTCalculatorGrid.RowHeight = {'3x', '2x'};
            IFTCalculatorGrid.ColumnWidth = {'1x', '3x'};
            IFTCalculatorGrid.RowSpacing = 20;
            IFTCalculatorGrid.ColumnSpacing = 20;
            IFTCalculatorGrid.Padding = [20 20 20 20];
            IFTCalculatorGrid.BackgroundColor = panelColor;

            % Left upper Panel
            % LUPanelWrapper = uigridlayout(IFTCalculatorGrid);
            % LUPanelWrapper.Layout.Row = [1 2];
            % LUPanelWrapper.Layout.Column = 1;
            % LUPanelWrapper.BackgroundColor = panelColor;
            % LUPanelWrapper.RowHeight = {'1x', '19x'};
            % LUPanelWrapper.ColumnWidth = {'1x', '9x'};

            % LULabel = uilabel(LUPanelWrapper);
            % LULabel.Layout.Row = 1;
            % LULabel.Layout.Column = 1;
            % LULabel.Text = '<b>①</b>';
            % LULabel.Interpreter = 'html';
            % LULabel.FontSize = 16;
            % LULabel.FontColor = [0 0 0];
            % LULabel.FontName = btnStyle.FontName;
            % LULabel.BackgroundColor = 'None';

            LUPanel = uigridlayout(IFTCalculatorGrid);
            LUPanel.Layout.Row = [1 2];
            LUPanel.Layout.Column = 1;
            LUPanel.Padding = [0 20 20 20];
            LUPanel.BackgroundColor = cardColor;
            LUPanel.RowHeight = {'1x', '1x', '1x', '1x', '1x', '1x', '1x', '1x', '1x', '1x'};
            LUPanel.ColumnWidth = {'3x', '2x'};

            % app.NeedleKnob = uiknob(LUPanel);
            % app.NeedleKnob.Layout.Row = 1;
            % app.NeedleKnob.Layout.Column = [1 2];
            % app.NeedleKnob.Limits = [0.1 1];
            % app.NeedleKnob.Value = 0.711;
            % app.NeedleKnob.ValueChangedFcn = createCallbackFcn(app, @NeedleKnobValueChanged, true);

            % app.NeedleKnobLabel = uilabel(LUPanel);
            % app.NeedleKnobLabel.Text = 'Needle Knob (mm)';
            % app.NeedleKnobLabel.Layout.Row = 2;
            % app.NeedleKnobLabel.Layout.Column = [1 2];
            % app.NeedleKnobLabel.FontSize = 20;
            % app.NeedleKnobLabel.FontColor = [0.2 0.2 0.2];
            % app.NeedleKnobLabel.FontName = btnStyle.FontName;
            % app.NeedleKnobLabel.HorizontalAlignment = 'center';
            % app.NeedleKnobLabel.VerticalAlignment = 'center';

            app.NeedleSlider = uislider(LUPanel);
            app.NeedleSlider.Layout.Row = 2;
            app.NeedleSlider.Layout.Column = [1 2];
            app.NeedleSlider.Limits = [0.1 1];
            app.NeedleSlider.Value = 0.711;
            app.NeedleSlider.FontName = btnStyle.FontName;
            app.NeedleSlider.ValueChangedFcn = createCallbackFcn(app, @NeedleSliderChanged, true);
            app.NeedleSlider.MajorTicks = 0.1:0.1:1.0;
            app.NeedleSlider.MinorTicks = 0.05:0.05:1.0;

            app.NeedlelengthmmEditFieldLabel = uilabel(LUPanel);
            app.NeedlelengthmmEditFieldLabel.Layout.Row = 1;
            app.NeedlelengthmmEditFieldLabel.Layout.Column = 1;
            app.NeedlelengthmmEditFieldLabel.Text = 'Needle tip diameter (mm)';
            app.NeedlelengthmmEditFieldLabel.FontSize = 20;
            app.NeedlelengthmmEditFieldLabel.FontColor = [0.2 0.2 0.2];
            app.NeedlelengthmmEditFieldLabel.FontName = btnStyle.FontName;

            app.NeedlelengthmmEditField = uieditfield(LUPanel, 'numeric');
            app.NeedlelengthmmEditField.Value = 0.711;
            app.NeedlelengthmmEditField.Layout.Row = 1;
            app.NeedlelengthmmEditField.Layout.Column = 2;
            app.NeedlelengthmmEditField.FontSize = 20;
            app.NeedlelengthmmEditField.FontName = btnStyle.FontName;
            app.NeedlelengthmmEditField.BackgroundColor = [1 1 1];
            app.NeedlelengthmmEditField.ValueChangedFcn = createCallbackFcn(app, @NeedlelengthmmEditFieldValueChanged, true);

            app.kgm3Slider = uislider(LUPanel);
            app.kgm3Slider.Layout.Row = 5;
            app.kgm3Slider.Layout.Column = [1 2];
            app.kgm3Slider.Limits = [10 1000];
            app.kgm3Slider.Value = 130;
            app.kgm3Slider.FontName = btnStyle.FontName;
            app.kgm3Slider.ValueChangedFcn = createCallbackFcn(app, @kgm3SliderChanged, true);
            app.kgm3Slider.MajorTicks = 0:100:1000;
            app.kgm3Slider.MinorTicks = 0:50:1000;

            app.kgm3EditFieldLabel = uilabel(LUPanel);
            app.kgm3EditFieldLabel.Text = 'Δρ (kg/m³)';
            app.kgm3EditFieldLabel.Layout.Row = 4;
            app.kgm3EditFieldLabel.Layout.Column = 1;
            app.kgm3EditFieldLabel.FontSize = 20;
            app.kgm3EditFieldLabel.FontColor = [0 0 0];
            app.kgm3EditFieldLabel.FontName = btnStyle.FontName;

            app.kgm3EditField = uieditfield(LUPanel, 'numeric');
            app.kgm3EditField.Value = 130;
            app.kgm3EditField.Layout.Row = 4;
            app.kgm3EditField.Layout.Column = 2;
            app.kgm3EditField.FontSize = 20;
            app.kgm3EditField.FontName = btnStyle.FontName;
            app.kgm3EditField.BackgroundColor = [1 1 1];
            app.kgm3EditField.ValueChangedFcn = createCallbackFcn(app, @kgm3EditFieldValueChanged, true);

            app.TempSlider = uislider(LUPanel);
            app.TempSlider.Layout.Row = 8;
            app.TempSlider.Layout.Column = [1 2];
            app.TempSlider.Limits = [0 100];
            app.TempSlider.Value = 20;
            app.TempSlider.FontName = btnStyle.FontName;
            app.TempSlider.ValueChangedFcn = createCallbackFcn(app, @TempSliderChanged, true);
            app.TempSlider.MajorTicks = 0:10:100;
            app.TempSlider.MinorTicks = 0:5:100;

            app.TempEditFieldLabel = uilabel(LUPanel);
            app.TempEditFieldLabel.Text = 'Temp (℃)';
            app.TempEditFieldLabel.Layout.Row = 7;
            app.TempEditFieldLabel.Layout.Column = 1;
            app.TempEditFieldLabel.FontSize = 20;
            app.TempEditFieldLabel.FontColor = [0 0 0];
            app.TempEditFieldLabel.FontName = btnStyle.FontName;

            app.TempEditField = uieditfield(LUPanel, 'numeric');
            app.TempEditField.Value = 20;
            app.TempEditField.Layout.Row = 7;
            app.TempEditField.Layout.Column = 2;
            app.TempEditField.FontSize = 20;
            app.TempEditField.FontName = btnStyle.FontName;
            app.TempEditField.BackgroundColor = [1 1 1];
            app.TempEditField.ValueChangedFcn = createCallbackFcn(app, @TempEditFieldValueChanged, true);

            app.AlgorithmDropDown = uidropdown(LUPanel);
            app.AlgorithmDropDown.Items = {'DRSF' 'ADSA' 'ADSA-DFO'};
            app.AlgorithmDropDown.Layout.Row = 10;
            app.AlgorithmDropDown.Layout.Column = [1 2];
            app.AlgorithmDropDown.FontSize = 20;
            app.AlgorithmDropDown.FontName = btnStyle.FontName;
            app.AlgorithmDropDown.BackgroundColor = [1 1 1];
            app.AlgorithmDropDown.ValueChangedFcn = createCallbackFcn(app, @AlgorithmDropDownValueChanged, true);

            % Right Upper Panel
            RUPanel = uigridlayout(IFTCalculatorGrid);
            RUPanel.Layout.Row = 1;
            RUPanel.Layout.Column = 2;
            RUPanel.Padding = [30 30 30 30];
            RUPanel.BackgroundColor = cardColor;
            RUPanel.RowHeight = {'1x'};
            RUPanel.ColumnWidth = {'1x', '1x'};
            RUPanel.RowSpacing = 20;
            RUPanel.ColumnSpacing = 20;

            app.UIAxes = uiaxes(RUPanel);
            app.UIAxes.Layout.Row = 1;
            app.UIAxes.Layout.Column = 1;
            app.UIAxes.FontSize = 18;
            app.UIAxes.FontName = btnStyle.FontName;
            title(app.UIAxes, 'Input Image', 'Color', [0 0 0], 'FontWeight', 'bold', 'FontName', btnStyle.FontName);
            app.UIAxes.XLabel.String = 'Horizontal Position (pixels)';
            app.UIAxes.XLabel.FontName = btnStyle.FontName;
            app.UIAxes.YLabel.String = 'Vertical Position (pixels)';
            app.UIAxes.YLabel.FontName = btnStyle.FontName;
            app.UIAxes.BackgroundColor = [1 1 1];
            app.UIAxes.Toolbar.Visible = 'on';
            enableDefaultInteractivity(app.UIAxes);

            app.UIAxes_2 = uiaxes(RUPanel);
            app.UIAxes_2.Layout.Row = 1;
            app.UIAxes_2.Layout.Column = 2;
            app.UIAxes_2.FontSize = 18;
            app.UIAxes_2.FontName = btnStyle.FontName;
            title(app.UIAxes_2, 'Analyzed Image', 'Color', [0 0 0], 'FontWeight', 'bold', 'FontName', btnStyle.FontName);
            app.UIAxes_2.XLabel.String = 'Horizontal Position (pixels)';
            app.UIAxes_2.XLabel.FontName = btnStyle.FontName;
            app.UIAxes_2.YLabel.String = 'Vertical Position (pixels)';
            app.UIAxes_2.YLabel.FontName = btnStyle.FontName;
            app.UIAxes_2.BackgroundColor = [1 1 1];
            app.UIAxes_2.Toolbar.Visible = 'on';
            enableDefaultInteractivity(app.UIAxes_2);

            % Right Lower Panel
            % RLPanelWrapper = uigridlayout(IFTCalculatorGrid);
            % RLPanelWrapper.Layout.Row = 2;
            % RLPanelWrapper.Layout.Column = 2;
            % RLPanelWrapper.BackgroundColor = panelColor;
            % RLPanelWrapper.RowHeight = {'1x', '4x'};
            % RLPanelWrapper.ColumnWidth = {'1x', '19x'};

            % RLLabel = uilabel(RLPanelWrapper);
            % RLLabel.Layout.Row = 1;
            % RLLabel.Layout.Column = 1;
            % RLLabel.Text = '<b>②<br>⑤</b>';
            % RLLabel.Interpreter = 'html';
            % RLLabel.FontSize = 16;
            % RLLabel.FontColor = [0 0 0];
            % RLLabel.FontName = btnStyle.FontName;
            % RLLabel.BackgroundColor = 'None';

            RLPanel = uigridlayout(IFTCalculatorGrid);
            RLPanel.Layout.Row = 2;
            RLPanel.Layout.Column = 2;
            RLPanel.Padding = [0 20 20 20];
            RLPanel.BackgroundColor = cardColor;
            RLPanel.RowHeight = {'2x', '1x'};
            RLPanel.ColumnWidth = {'1x'};

            TextGrid = uigridlayout(RLPanel);
            TextGrid.Layout.Row = 1;
            TextGrid.Layout.Column = 1;
            TextGrid.RowHeight = {'1x'};
            TextGrid.ColumnWidth = {'1x', '1x'};
            TextGrid.ColumnSpacing = 50;
            TextGrid.Padding = [10 10 10 10];
            TextGrid.BackgroundColor = cardColor;

            app.InstructionsLabel = uilabel(TextGrid);
            app.InstructionsLabel.Interpreter = 'html';
            app.InstructionsLabel.WordWrap = 'on';
            app.InstructionsLabel.Layout.Row = 1;
            app.InstructionsLabel.Layout.Column = 1;
            % app.InstructionsLabel.Padding = [10 10 10 10];
            app.InstructionsLabel.FontSize = 18;
            app.InstructionsLabel.FontName = btnStyle.FontName;
            app.InstructionsLabel.BackgroundColor = cardColor;
            app.InstructionsLabel.FontColor = [0 0 0];
            app.InstructionsLabel.FontWeight = 'bold';

            app.OutputLabel = uilabel(TextGrid);
            app.OutputLabel.Interpreter = 'html';
            app.OutputLabel.WordWrap = 'on';
            app.OutputLabel.Layout.Row = 1;
            app.OutputLabel.Layout.Column = 2;
            % app.OutputLabel.Padding = [10 10 10 10];
            app.OutputLabel.FontSize = 18;
            app.OutputLabel.FontName = btnStyle.FontName;
            app.OutputLabel.BackgroundColor = cardColor;
            app.OutputLabel.FontColor = [0 0 0];

            ButtonsGrid = uigridlayout(RLPanel);
            ButtonsGrid.Layout.Row = 2;
            ButtonsGrid.Layout.Column = 1;
            ButtonsGrid.RowHeight = {'1x'};
            ButtonsGrid.ColumnWidth = {'1x', '1x', '1x', '1x', '1x'};
            ButtonsGrid.ColumnSpacing = 12;
            ButtonsGrid.Padding = [10 10 10 10];
            ButtonsGrid.BackgroundColor = cardColor;

            app.LoadButton = uibutton(ButtonsGrid, 'push');
            app.LoadButton.Text = 'Load Image';
            app.LoadButton.Layout.Row = 1;
            app.LoadButton.Layout.Column = 1;
            app.LoadButton.FontSize = btnStyle.FontSize;
            app.LoadButton.BackgroundColor = btnStyle.BackgroundColor;
            app.LoadButton.FontColor = btnStyle.FontColor;
            app.LoadButton.FontName = btnStyle.FontName;
            app.LoadButton.ButtonPushedFcn = createCallbackFcn(app, @LoadButtonPushed, true);

            app.CropProcessButton = uibutton(ButtonsGrid, 'push');
            app.CropProcessButton.Text = 'Crop & Process';
            app.CropProcessButton.Layout.Row = 1;
            app.CropProcessButton.Layout.Column = 2;
            app.CropProcessButton.FontSize = btnStyle.FontSize;
            app.CropProcessButton.BackgroundColor = btnStyle.BackgroundColor;
            app.CropProcessButton.FontColor = btnStyle.FontColor;
            app.CropProcessButton.FontName = btnStyle.FontName;
            app.CropProcessButton.ButtonPushedFcn = createCallbackFcn(app, @CropAndProcessPushed, true);

            app.SaveButton = uibutton(ButtonsGrid, 'push');
            app.SaveButton.Text = 'Save Report';
            app.SaveButton.Layout.Row = 1;
            app.SaveButton.Layout.Column = 3;
            app.SaveButton.FontSize = btnStyle.FontSize;
            app.SaveButton.BackgroundColor = btnStyle.BackgroundColor;
            app.SaveButton.FontColor = btnStyle.FontColor;
            app.SaveButton.FontName = btnStyle.FontName;
            app.SaveButton.ButtonPushedFcn = createCallbackFcn(app, @SaveButtonPushed, true);

            app.ResetButton = uibutton(ButtonsGrid, 'push');
            app.ResetButton.Text = 'Reset';
            app.ResetButton.Layout.Row = 1;
            app.ResetButton.Layout.Column = 4;
            app.ResetButton.FontSize = btnStyle.FontSize;
            app.ResetButton.BackgroundColor = btnStyle.BackgroundColor;
            app.ResetButton.FontColor = btnStyle.FontColor;
            app.ResetButton.FontName = btnStyle.FontName;
            app.ResetButton.ButtonPushedFcn = createCallbackFcn(app, @ResetButtonPushed, true);

            app.ExitButton = uibutton(ButtonsGrid, 'push');
            app.ExitButton.Text = 'Exit';
            app.ExitButton.Layout.Row = 1;
            app.ExitButton.Layout.Column = 5;
            app.ExitButton.FontSize = btnStyle.FontSize;
            app.ExitButton.BackgroundColor = btnStyle.BackgroundColor;
            app.ExitButton.FontColor = btnStyle.FontColor;
            app.ExitButton.FontName = btnStyle.FontName;
            app.ExitButton.ButtonPushedFcn = createCallbackFcn(app, @ExitButtonPushed, true);

            % Initialize state
            ResetButtonPushed(app, []);
            TheoryChanged(app, 1);
            TutorialStepChanged(app, 1);

            % Show the figure
            app.UIFigure.Visible = 'on';
        end
    end

    methods (Static, Access = private)
        % Process functions for each algorithm
        function result = processDRSF(app, params, procImgBub, rectout_drop, procImgNed, rectout_ned)
            result = DRSF(app, params, procImgBub, rectout_drop, procImgNed, rectout_ned);
        end

        function result = processADSA(app, params, procImgBub, rectout_drop, procImgNed, rectout_ned)
            result = ADSA(app, params, procImgBub, rectout_drop, procImgNed, rectout_ned);
        end

        function result = processADSADFO(app, params, procImgBub, rectout_drop, procImgNed, rectout_ned)
            result = ADSADFO(app, params, procImgBub, rectout_drop, procImgNed, rectout_ned);
        end

        function result = attachAlgorithm(result, algorithm)
            if isa(result, 'containers.Map')
                result("algorithm") = algorithm;
            elseif isstruct(result)
                result.algorithm = string(algorithm);
            end
        end

        function output = formatDRSFResult(~, res)
            % gammaR0Beta = surface_tension_app.getResultValue(res, "gammaR0Beta");
            gammaEdgeApprox = surface_tension_app.getResultValue(res, "gammaEdgeApprox");
            pix2mm = surface_tension_app.getResultValue(res, "pix2mm");
            output = sprintf(['&ensp;&ensp;<b>γ from DRSF</b>\t\t = %.2f mN/m\n' ...
                '&ensp;&ensp;<b>Px to mm conversion</b> = %.4f mm/px'], ...
                gammaEdgeApprox, pix2mm);
        end

        function output = formatADSAReturn(~, res)
            output = surface_tension_app.formatAdsaLikeResult('ADSA       ', res);
        end

        function output = formatADSADFOReturn(~, res)
            output = surface_tension_app.formatAdsaLikeResult('ADSA-DFO', res);
        end

        function output = formatAdsaLikeResult(label, res)
            gamma = surface_tension_app.getResultValue(res, "gamma");
            bo = surface_tension_app.getResultValue(res, "Bo");
            pix2mm = surface_tension_app.getResultValue(res, "pix2mm");
            output = sprintf(['&ensp;&ensp;<b>γ from %s</b>\t = %.2f mN/m\n' ...
                '&ensp;&ensp;<b>Bond number</b>\t\t = %.2f\n' ...
                '&ensp;&ensp;<b>Px to mm conversion</b> = %.4f mm/px'], ...
                label, gamma, bo, pix2mm);
        end

        function T = buildDRSFTable(~, results)
            keys = ["gammaEdgeApprox","pix2mm","DE","DS","Sigma","beta","R0"];
            names = {'gamma_from_DEDS mN/m', 'pixels_to_mm mm/px', 'DE px','DS px','Sigma','Beta','R0 px'};
            T = surface_tension_app.buildMapTable(results, keys, names);
        end

        function T = buildADSATable(~, results)
            keys = ["gamma","Bo","pix2mm","Ra","rmse"];
            names = {'gamma mN/m', 'bond_number', 'pixels_to_mm mm/px', 'Ra m', 'RMSE'};
            T = surface_tension_app.buildMapTable(results, keys, names);
        end

        function T = buildADSADFOTable(~, results)
            keys = ["gamma","Bo","pix2mm","Ra","rmse","dz","sR"];
            names = {'gamma mN/m', 'bond_number', 'pixels_to_mm mm/px', 'Ra m', 'RMSE', 'dz m', 'sR scale'};
            T = surface_tension_app.buildMapTable(results, keys, names);
        end

        function T = buildMapTable(results, requiredKeys, columnNames)
            numResults = numel(results);
            numColumns = numel(requiredKeys);
            imgID = double.empty(0,1);
            columns = cell(1, numColumns);
            for idx = 1:numColumns
                columns{idx} = double.empty(0,1);
            end
            for i = 1:numResults
                data = results{i};
                if ~surface_tension_app.hasRequiredKeys(data, requiredKeys)
                    continue;
                end
                rowIdx = numel(imgID) + 1;
                imgID(rowIdx,1) = rowIdx;
                for k = 1:numColumns
                    key = requiredKeys(k);
                    columns{k}(rowIdx,1) = surface_tension_app.getResultValue(data, key);
                end
            end
            varNames = ['Image', columnNames];
            if isempty(imgID)
                T = surface_tension_app.emptyTable(varNames);
            else
                T = table(imgID, columns{:}, 'VariableNames', varNames);
            end
        end

        function tf = hasRequiredKeys(resultData, keys)
            keyList = surface_tension_app.toKeyList(keys);
            if isa(resultData, 'containers.Map')
                tf = all(cellfun(@(k) isKey(resultData, k), keyList));
            elseif isstruct(resultData)
                tf = all(isfield(resultData, keyList));
            else
                tf = false;
            end
        end

        function value = getResultValue(resultData, key)
            keyName = surface_tension_app.toScalarKey(key);
            if isa(resultData, 'containers.Map')
                if ~isKey(resultData, keyName)
                    error('surface_tension_app:MissingKey', 'Result missing key "%s".', keyName);
                end
                value = resultData(keyName);
            elseif isstruct(resultData)
                if ~isfield(resultData, keyName)
                    error('surface_tension_app:MissingField', 'Result missing field "%s".', keyName);
                end
                value = resultData.(keyName);
            else
                error('surface_tension_app:UnsupportedResultType', ...
                    'Unsupported result type: %s', class(resultData));
            end
        end

        function keyList = toKeyList(keys)
            if isstring(keys)
                keyList = cellstr(keys);
            elseif ischar(keys)
                keyList = {keys};
            elseif iscell(keys)
                keyList = cellfun(@surface_tension_app.toScalarKey, keys, 'UniformOutput', false);
            else
                error('surface_tension_app:InvalidKeyType', 'Keys must be string, char, or cell array.');
            end
        end

        function keyName = toScalarKey(key)
            if isstring(key)
                if numel(key) ~= 1
                    error('surface_tension_app:InvalidKey', 'Key must be a scalar string or char.');
                end
                keyName = char(key);
            elseif ischar(key)
                keyName = key;
            elseif iscell(key) && numel(key) == 1
                keyName = surface_tension_app.toScalarKey(key{1});
            else
                error('surface_tension_app:InvalidKey', 'Key must be a scalar string or char.');
            end
        end

        function T = emptyTable(varNames)
            emptyCols = cell(1, numel(varNames));
            for i = 1:numel(varNames)
                emptyCols{i} = double.empty(0,1);
            end
            T = table(emptyCols{:}, 'VariableNames', varNames);
        end
    end

    methods (Access = public)
        % main function to create the app
        function app = surface_tension_app
            addpath('./functions')
            app.CurrentParameters = app.DefaultParameters;
            createComponents(app)
            registerApp(app, app.UIFigure)
            if nargout == 0
                clear app
            end
        end

        function delete(app)
            delete(app.UIFigure)
        end
    end
end