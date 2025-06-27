%[text] # <u>DPS (P/N: 1011457) Data Analysis Script</u>
%[text] #### Single Directory
%[text] #### MTI Compression Data
%[text] ####         Force @ 0\.2": 275 ± 95 lbf (180 \- 370 lbf)
%[text] ####         Force @ 0\.7": 440 ± 145 lbf (295 \- 585 lbf)
%[text] ####         Work @ 0\.7": 193 ± 67 lbf (126 \- 260 lbf)
% Prompts user to select working directory (Contains 'data' folder)
% Defines pass/fail thresholds for force and work
% Pulls data and populates into data structure
% Creates 'Results' folder inside working directory for all outputs
% Plots the f-d and w-d graphs; print as separate PDFs to 'Results' folder
% Evaluates force vs. displacement and work vs. displacement; writes pass/fail summary csv to 'Results' folder
% Creates compiled csv to 'Results' folder of Force, Work, Displacement for all test sets
% Added error-logging for and creates 'Flagged Curves' report for datasets that:
%   Start above 2 or move >.15" before
%   Displace >.15" before crossing 2lbf threshold
%%
%Syntax
% To investigate specific curves in the Matlab plot:
%   Click the curve of interest in the Matlab figure
%   Type get(gco, 'UserData') in Command Window
%   Returns ID of curve in question

% To Highlight specific curve:
%   When prompted, enter either:
%       - Dataset name (e.g., 'PN1011457_MO31456_344-01')
%       - Numeric index of the dataset (e.g., 5)
%   The curve will be highlighted bold and black in the plot

%%
%%Changelog - V5.0 - June 2025 (Final Release)
% Updated currentDateStr command to use datetime instead of datestr
% Preallocated legendHandles and legendEntries for speed
% Linked curve colors to legend colors in work vs. displacement plot
% Create addiional output CSV of compiled data:
%   To include force, displacement, and work data for each test set.
%   This will be in addition to the existing output work csv.
%   Created helper function for csv creation to keep format consistent
% Added helper functions for plot styling
% Corrected force plot; was doubling adjustment step incorrectly
% Added UserData tags to ALL curves in the plots for full traceability
% Added flagged curve logging for:
%   - High displacement to reach 2 lbf
%   - Excessive raw start force

%%
% Highlighting for error-checking. Set to true to enable interactive curve highlighting
highlightEnable = false;

% Prompt user to select either:
%   - A parent folder containing multiple MO folders
%   - A single MO folder with its own 'data' subfolder
parentFolder = uigetdir(pwd, 'Select Working Directory. This can be a single MO folder or a parent folder containing multiple MOs.');

% Validate selection
if parentFolder == 0
    disp('Folder selection canceled. Exiting script.');
    return;
end

% Search for valid MO folders
if exist(fullfile(parentFolder, 'data'), 'dir')
    folderList = {parentFolder}; % Single MO mode
else
    subdirs = dir(parentFolder);
    subdirs = subdirs([subdirs.isdir] & ~ismember({subdirs.name}, {'.', '..'}));
    folderList = {};

    for i = 1:length(subdirs)
        subMOpath = fullfile(parentFolder, subdirs(i).name);
        if exist(fullfile(subMOpath, 'data'), 'dir')
            folderList{end+1} = subMOpath;
        end
    end

    if isempty(folderList)
        disp('No valid MO folders with "data" subfolders found. Exiting.');
        return;
    end
end

% Create 'Results' folder inside working directory for all outputs
resultsFolder = fullfile(parentFolder, 'Results');
if ~exist(resultsFolder, 'dir')
    mkdir(resultsFolder);
end
%%
% Define parameters, pass/fail thresholds
fz = 2; % Set zeroing value, lbf
gate1 = 0.2; % Lower Gate
gate2 = 0.7; % Upper Gate

% Define Force Gates for each displacement
val0p2USL = 370; % Upper limit returned force @ 0.2" displacement, lbf
val0p2LSL = 180; % Lower limit returned force @ 0.2" displacement, lbf
val0p7USL = 585; % Upper limit returned force @ 0.7" displacement, lbf
val0p7LSL = 295; % Lower limit returned force @ 0.7" displacement, lbf

% Define Work Value Limits at 0.7" displacement
work_Ul = 260; % Upper work limit, in-lbf
work_Ll = 126; % Lower Work Limit, in-lbf

% Error-logging thresholds
fzMaxThreshold = 0.1; % Max acceptable displacement to reach 2 lbf
startForceThreshold = 2; % Max acceptable starting force BEFORE zeroing, lbf

% Initialize counters
totalFiles = 0;
failCount0p2 = 0;
failCount0p7 = 0;
failCountWork = 0;

% Initialize flagged curve trackers
highFzList = {};
earlyStartList = {};

% Loop through each valid MO folder
for f = 1:length(folderList) %[output:group:8fb21921]

    % Extract MO/ER Number from folder name
    tokens = regexp(folderList{f}, '(MO\d{5}|ER\d{3,5})', 'match');
    if ~isempty(tokens)
        mo_er_number = strtrim(tokens{1});
    else
        mo_er_number = 'Unknown MO/ER';
    end

    % Generate path list
    mainsearchpath = fullfile(folderList{f}, 'data');
    pathlist = generatePathList(mainsearchpath);

    % Display MO/ER and pathlist
    disp(['Processing: ', mo_er_number]); %[output:7d801925]
    disp('Path List:'); %[output:51a748f4]
    disp(pathlist); %[output:5daf1833]

    % Extract data from .DAT files and put into data structure
    skiplines = 4; % Ignore first four lines of data
    columnnames = {'force', 'disp', 'time'}; % Names of columns to be extracted
    columnindexes = [1, 2, 4]; % Column index corresponding to 'columnnames'
    data = getCSVdata(pathlist, skiplines, columnnames, columnindexes);

    % Process each dataset in current MO folder
    for i = 1:length(data)
        totalFiles = totalFiles + 1;

        % Ensure force and displacement data exist
        if isempty(data(i).force) || isempty(data(i).disp)
            warning('Skipping dataset %d: Empty force or displacement data.', i);
            continue;
        end

        % Sort force & displacement in increasing displacement order
        [data(i).disp, sortIdx] = sort(data(i).disp);
        data(i).force = data(i).force(sortIdx);

        % Capture raw starting force BEFORE trimming
        rawStartForce = data(i).force(1);

        % Find index where force is closest to 2 lbf
        [~, fz_index] = min(abs(data(i).force - fz));

        % Trim all earlier data points
        data(i).force = data(i).force(fz_index:end);
        data(i).disp = data(i).disp(fz_index:end);

        % Store displacement at this index (~2 lbf point)
        data(i).fz = data(i).disp(1);

        % Shift displacement so that this point is now zero
        data(i).disp = data(i).disp - data(i).fz;

        % Ensure strictly increasing displacement (prevents interp1 errors)
        for j = 2:length(data(i).disp)
            if data(i).disp(j) <= data(i).disp(j-1)
                data(i).disp(j) = data(i).disp(j-1) + 1e-10;
            end
        end

        % Interpolate precise displacement at exactly 2 lbf crossing
        fstop1 = find(data(i).force > fz, 1);
        if isempty(fstop1)
            warning('Skipping dataset %d: No valid force values greater than %f.', i, fz);
            disp(['Dataset Skipped: ', data(i).datasetname]);
            continue;
        end

        fstart1 = max(1, fstop1 - 1);
        if data(i).force(fstop1) == data(i).force(fstart1)
            disp_start = data(i).disp(fstart1);
        else
            disp_start = data(i).disp(fstart1) + ...
                ((fz - data(i).force(fstart1)) / (data(i).force(fstop1) - data(i).force(fstart1))) * ...
                (data(i).disp(fstop1) - data(i).disp(fstart1));
        end

        % Update zeroing displacement based on interpolation
        data(i).fz = disp_start;
        data(i).disp = data(i).disp - data(i).fz;

        % Re-check strictly increasing displacement
        for j = 2:length(data(i).disp)
            if data(i).disp(j) <= data(i).disp(j-1)
                data(i).disp(j) = data(i).disp(j-1) + 1e-10;
            end
        end

        % Evaluate force at 0.2" and 0.7" displacement
        try
            data(i).val0p2 = interp1(data(i).disp, data(i).force, 0.2);
            data(i).val0p7 = interp1(data(i).disp, data(i).force, 0.7);
        catch
            % Add small noise to prevent interpolation errors
            noise1 = rand(length(data(i).force), 1) * 1e-6;
            noise2 = rand(length(data(i).disp), 1) * 1e-6;
            data(i).val0p2 = interp1(data(i).disp + noise2, data(i).force + noise1, 0.2);
            data(i).val0p7 = interp1(data(i).disp + noise2, data(i).force + noise1, 0.7);
        end

        % Determine pass/fail at 0.2" and 0.7"
        data(i).val0p2Result = determinePassFail(data(i).val0p2, val0p2LSL, val0p2USL);
        if ~strcmp(data(i).val0p2Result, 'Pass')
            failCount0p2 = failCount0p2 + 1;
        end

        data(i).val0p7Result = determinePassFail(data(i).val0p7, val0p7LSL, val0p7USL);
        if ~strcmp(data(i).val0p7Result, 'Pass')
            failCount0p7 = failCount0p7 + 1;
        end

        % Calculate work to 0.7" displacement
        idx0p7 = find(data(i).disp <= 0.7, 1, 'last');
        if isempty(idx0p7)
            data(i).work = NaN;
            data(i).workResult = 'No Data';
        else
            disp_adj = data(i).disp(1:idx0p7);
            force_adj = data(i).force(1:idx0p7);
            data(i).work = trapz(disp_adj, force_adj);
            data(i).workResult = determinePassFail(data(i).work, work_Ll, work_Ul);

            if ~strcmp(data(i).workResult, 'Pass')
                failCountWork = failCountWork + 1;
            end
        end

        % ------------------------------
        % Logging flagged curves
        % ------------------------------

        % High-fz: Displacement to reach 2 lbf exceeds threshold
        if data(i).fz > fzMaxThreshold
            highFzList{end+1} = data(i).datasetname;
        end

        % Early-start: Raw starting force BEFORE trimming exceeds threshold
        if rawStartForce > startForceThreshold
            earlyStartList{end+1} = data(i).datasetname;
        end
    end

    % Generate flagged curve report for current MO
    writeFlaggedCurvesCSV(highFzList, earlyStartList, resultsFolder, mo_er_number); %[output:5d53d980]

    % Write data structure to CSV for current MO
    writestructure2(data, [1, 6, 8, 7, 9, 10, 11], resultsFolder, mo_er_number); %[output:29c98ef4]

    % Plot and export Force vs. Displacement
    plotForceVsDisp(data, mo_er_number, resultsFolder, highlightEnable); %[output:4fd55cdd] %[output:50ccf71f]

    % Plot and export Work vs. Displacement
    plotWorkVsDisp(data, mo_er_number, resultsFolder, highlightEnable); %[output:21cd50b5] %[output:4a153fe0]

    % Generate compiled Force, Work, Displacement output CSV
    writeCompiledDataCSV(data, resultsFolder, mo_er_number); %[output:50a806f9]

end %[output:group:8fb21921]

% Display counters
disp(['Total Files Evaluated: ', num2str(totalFiles)]); %[output:1c1a86d2]
disp(['Files Failed at 0.2" Displacement: ', num2str(failCount0p2)]); %[output:5ed1d762]
disp(['Files Failed at 0.7" Displacement: ', num2str(failCount0p7)]); %[output:354a42c9]
disp(['Files Failed for Work Values: ', num2str(failCountWork)]); %[output:8a739eb8]
%%
function pathlist = generatePathList(mainsearchpath)
    % Search for all files in the directory
    allFiles = dir(fullfile(mainsearchpath, '*.*'));

    % Filter only .dat files (case-insensitive)
    pathlist = {};
    for i = 1:numel(allFiles)
        [~, ~, ext] = fileparts(allFiles(i).name); % Extract file extension
        if strcmpi(ext, '.dat') % Case-insensitive match
            pathlist{end+1} = fullfile(mainsearchpath, allFiles(i).name);
        end
    end

    % Convert to column cell array
    pathlist = pathlist(:);
end


function [data] = getCSVdata(pathlist, skiplines, columnnames, columnindexes)
    % Opens test files and reads columns of data to an output structure
    numFiles = length(pathlist);
    maxRows = 800; % Adjust this value based on the expected size of your data
    %Note: common file length is ~330 lines

    data(numFiles).datasetname = '';
    for k = 1:length(columnnames)
        data(numFiles).(columnnames{k}) = NaN(maxRows, 1);
    end

    for j = 1:numFiles
        try
            % Check if the file exists
            if exist(pathlist{j}, 'file') ~= 2
                error('File not found: %s', pathlist{j});
            end
            
            delimitedpath = textscan(pathlist{j}, '%s', 'delimiter', '\');
            datasetname = delimitedpath{1}{end};
            data(j).datasetname = datasetname;

            fid = fopen(pathlist{j});
            if fid == -1
                error('Failed to open file: %s', pathlist{j});
            end
            
            % Skip lines
            for i = 1:skiplines
                fgetl(fid);
            end

            i = 1;
            while ~feof(fid)
                line = fgetl(fid);
                if ~isempty(line)
                    parsedline = textscan(line, '%f', 'delimiter', ',');
                    parsedline = parsedline{1};

                    if i > maxRows
                        maxRows = maxRows * 2;
                        for k = 1:length(columnnames)
                            data(j).(columnnames{k})(maxRows, 1) = NaN;
                        end
                    end

                    for k = 1:length(columnnames)
                        try
                            data(j).(columnnames{k})(i, 1) = parsedline(columnindexes(k));
                        catch
                            fprintf(['\nbad file: ' data(j).datasetname '\n']);
                            fclose(fid);
                            break;
                        end
                    end
                    i = i + 1;
                end
            end

            for k = 1:length(columnnames)
                data(j).(columnnames{k}) = data(j).(columnnames{k})(1:i-1);
            end
            fclose(fid);
        catch err
            % Handle any errors that occur during file reading
            warning('Error reading file: %s\n%s', pathlist{j}, err.message);
        end
    end
end


function result = determinePassFail(value, lowerLimit, upperLimit)
    if value > upperLimit
        result = 'High';
    elseif value < lowerLimit
        result = 'Low';
    else
        result = 'Pass';
    end
end

function [] = writestructure2(structure, ifields, resultsFolder, mo_er_number)
%% Writes Pass/Fail Summary CSV to Results folder
%% Inputs:
%   structure    - data structure
%   ifields      - indices of fields to include
%   resultsFolder - path to Results folder
%   mo_er_number - MO/ER number for file naming

% Construct full filename
fullFileName = fullfile(resultsFolder, [mo_er_number, ' Pass_Fail_Summary.csv']);

fields = fieldnames(structure);

% Add new column for overall Pass/Fail status
for i = 1:length(structure)
    val0p2Pass = strcmp(structure(i).val0p2Result, 'Pass');
    val0p7Pass = strcmp(structure(i).val0p7Result, 'Pass');
    workPass = strcmp(structure(i).workResult, 'Pass');

    % Apply the pass/fail logic
    if val0p2Pass && (val0p7Pass || workPass) || (val0p2Pass && val0p7Pass && workPass)
        structure(i).PassFail = 'Pass';
    else
        structure(i).PassFail = 'Fail';
    end
end

% Open file for writing
fid = fopen(fullFileName, 'w');
if fid == -1
    error('Cannot open file for writing: %s', fullFileName);
end

% Add "PassFail" to header fields
headerFields = [fields(ifields)', {'PassFail'}];

% Write header row
fprintf(fid, '%s,', headerFields{1:end-1});
fprintf(fid, '%s\n', headerFields{end});

% Write data rows
numRows = length(structure);
for i = 1:numRows
    for j = 1:length(headerFields)
        fieldName = headerFields{j};
        value = structure(i).(fieldName);

        if isnumeric(value)
            valueStr = num2str(value);
        elseif ischar(value)
            valueStr = value;
        else
            valueStr = 'NaN';
        end

        if j < length(headerFields)
            fprintf(fid, '%s,', valueStr);
        else
            fprintf(fid, '%s\n', valueStr);
        end
    end
end

fclose(fid);
disp(['Pass/Fail Summary saved: ', fullFileName]);
end

function writeCompiledDataCSV(data, resultsFolder, mo_er_number)
%% Compiles Force, Work, and Displacement data into a single CSV in Results folder

disp('Generating compiled Force, Work, and Displacement CSV...');

% Pre-build header rows
headerRow1 = {};
headerRow2 = {};

% Find max data length
maxLength = 0;
for i = 1:length(data)
    maxLength = max(maxLength, length(data(i).disp));
end

% Preallocate output array
compiledData = NaN(maxLength, 3 * length(data));

% Build data matrix and headers
for i = 1:length(data)
    dispAdj = data(i).disp;
    forceAdj = data(i).force;
    workAdj = cumtrapz(dispAdj, forceAdj);

    colStart = (i - 1) * 3 + 1;

    compiledData(1:length(forceAdj), colStart) = forceAdj;
    compiledData(1:length(workAdj), colStart + 1) = workAdj;
    compiledData(1:length(dispAdj), colStart + 2) = dispAdj;

    cleanName = regexprep(data(i).datasetname, '_\d{3}\.Dat$', '');
    headerRow1{colStart} = cleanName;
    headerRow1{colStart + 1} = cleanName;
    headerRow1{colStart + 2} = cleanName;

    headerRow2{colStart} = 'Force (lbf)';
    headerRow2{colStart + 1} = 'Work (in-lbf)';
    headerRow2{colStart + 2} = 'Disp (in.)';
end

% Construct full filename
fullFileName = fullfile(resultsFolder, [mo_er_number, ' Compiled_Force_Work_Disp.csv']);

% Open file
fid = fopen(fullFileName, 'w');
if fid == -1
    error('Cannot open file for writing: %s', fullFileName);
end

% Write header rows
fprintf(fid, '%s', headerRow1{1});
for j = 2:length(headerRow1)
    fprintf(fid, ',%s', headerRow1{j});
end
fprintf(fid, '\n');

fprintf(fid, '%s', headerRow2{1});
for j = 2:length(headerRow2)
    fprintf(fid, ',%s', headerRow2{j});
end
fprintf(fid, '\n');

% Write data rows
for row = 1:maxLength
    for col = 1:size(compiledData, 2)
        if ~isnan(compiledData(row, col))
            fprintf(fid, '%g', compiledData(row, col));
        end
        if col < size(compiledData, 2)
            fprintf(fid, ',');
        else
            fprintf(fid, '\n');
        end
    end
end

fclose(fid);
disp(['Compiled data saved: ', fullFileName]);
end

function applyPlotStyling(figHandle)
%% Applies consistent styling to plot for readability and printing

set(figHandle, 'Color', 'w'); % Figure background

ax = get(figHandle, 'CurrentAxes');
set(ax, 'Color', 'w', 'XColor', 'k', 'YColor', 'k', 'FontSize', 10, 'FontWeight', 'bold');
set(findall(figHandle, '-property', 'FontSize'), 'FontSize', 12);
set(figHandle, 'PaperOrientation', 'Landscape', 'PaperPositionMode', 'auto');
end

function highlightCurve(handleArray, data)
%% Optional highlighting of plotted curves by dataset name or index
%% Input:
%   handleArray - array of plot handles for the current figure
%   data - full data structure containing dataset names

highlightChoice = input('Enter dataset name or index to highlight (leave blank to skip): ', 's');

if ~isempty(highlightChoice)
    found = false;

    % Check if numeric index
    numChoice = str2double(highlightChoice);
    if ~isnan(numChoice) && numChoice >= 1 && numChoice <= length(data)
        % Highlight by index
        set(handleArray(numChoice), 'LineWidth', 2.5, 'Color', 'k');
        disp(['Highlighted dataset: ', data(numChoice).datasetname]);
        found = true;
    else
        % Highlight by dataset name
        for i = 1:length(handleArray)
            if strcmp(handleArray(i).UserData, highlightChoice)
                set(handleArray(i), 'LineWidth', 2.5, 'Color', 'k');
                disp(['Highlighted dataset: ', highlightChoice]);
                found = true;
                break;
            end
        end
    end

    if ~found
        warning('No matching dataset found for: %s', highlightChoice);
    end
end
end

function writeFlaggedCurvesCSV(highFzList, earlyStartList, resultsFolder, mo_er_number)
%% Writes a CSV report listing datasets flagged for high-fz or early start force
%% Inputs:
%   highFzList      - Cell array of dataset names with excessive displacement to 2 lbf
%   earlyStartList  - Cell array of dataset names with excessive raw start force
%   resultsFolder   - Path to the Results folder
%   mo_er_number    - String used to name output file

% Construct full filename in Results folder
fullFileName = fullfile(resultsFolder, [mo_er_number, ' Flagged_Curves_Review.csv']);

% Open file
fid = fopen(fullFileName, 'w');
if fid == -1
    error('Cannot open file for writing: %s', fullFileName);
end

% Write header
fprintf(fid, 'High-fz Curves (Displacement to 2 lbf > Threshold)\n');

% Write high-fz list
if isempty(highFzList)
    fprintf(fid, 'None\n');
else
    for i = 1:length(highFzList)
        fprintf(fid, '%s\n', highFzList{i});
    end
end

% Spacer
fprintf(fid, '\n');

% Write early start list
fprintf(fid, 'Early-Start Curves (Raw Start Force > Threshold)\n');
if isempty(earlyStartList)
    fprintf(fid, 'None\n');
else
    for i = 1:length(earlyStartList)
        fprintf(fid, '%s\n', earlyStartList{i});
    end
end

% Close file
fclose(fid);
disp(['Flagged curve report saved: ', fullFileName]);
end

function plotForceVsDisp(data, mo_er_number, resultsFolder, highlightEnable)
%% Plots Force vs. Displacement with failure highlighting
%% Saves PDF to Results folder
%% Optional interactive highlighting based on dataset name or index

% Create figure
fig1 = figure;
hold on;

legendHandles = gobjects(length(data), 1); % Preallocate for legend
legendEntries = cell(length(data), 1);     % Preallocate for legend text
legendCounter = 0;                         % Initialize counter
allHandles = gobjects(1, length(data));    % Store curve handles for highlighting

% Loop through each dataset
for i = 1:length(data)
    dispAdj = data(i).disp;
    forceAdj = data(i).force;

    % Identify failure cases
    fail0p2 = ~strcmp(data(i).val0p2Result, 'Pass');
    fail0p7 = ~strcmp(data(i).val0p7Result, 'Pass');

    % Assign curve color and label based on failure condition
    if fail0p2 && fail0p7
        curveColor = 'r'; % Red for failure at both points
        failLabel = 'Fail 0.2" & 0.7"';
    elseif fail0p2
        curveColor = 'm'; % Magenta for failure at 0.2"
        failLabel = 'Fail 0.2"';
    elseif fail0p7
        curveColor = 'b'; % Blue for failure at 0.7"
        failLabel = 'Fail 0.7"';
    else
        curveColor = 'g'; % Green for passing both gates
        failLabel = '';
    end

    % Plot curve with corresponding color
    h = plot(dispAdj, forceAdj, '-', 'Color', curveColor);

    % Attach dataset name to UserData for traceability
    h.UserData = data(i).datasetname;

    % Store handle
    allHandles(i) = h;

    % Add to legend if failure detected
    if ~isempty(failLabel)
        cleanName = regexprep(data(i).datasetname, '_\d{3}\.Dat$', '');
        legendCounter = legendCounter + 1;
        legendHandles(legendCounter) = h;
        legendEntries{legendCounter} = sprintf('%s (%s)', cleanName, failLabel);
    end
end

% Trim legend arrays
legendHandles = legendHandles(~cellfun(@isempty, legendEntries));
legendEntries = legendEntries(~cellfun(@isempty, legendEntries));

% Add reference lines
plot([0.2 0.2], [180 370], 'r-*');
plot([0.7 0.7], [295 585], 'r-*');

% Add title and labels
title({mo_er_number, 'Force vs. Displacement'}, 'FontSize', 14, 'FontWeight', 'bold', 'Color', 'k');
xlabel('Displacement (in.)', 'FontSize', 12, 'FontWeight', 'bold');
ylabel('Force (lbf)', 'FontSize', 12, 'FontWeight', 'bold');
xlim([0 1]);
grid on;

% Show legend if failures present
if ~isempty(legendEntries)
    if length(legendEntries) > 10
        legendPos = 'northeast';
    else
        legendPos = 'northwest';
    end
    legend(legendHandles, legendEntries, 'Location', legendPos, 'Interpreter', 'none', 'FontSize', 10);
end

hold off;
applyPlotStyling(fig1);

% Save PDF
currentDateStr = char(datetime('now', 'Format', 'yyyy-MM-dd_HH-mm-ss'));
forceFilename = fullfile(resultsFolder, [mo_er_number, ' Force_vs_Displacement_', currentDateStr, '.pdf']);
print(fig1, forceFilename, '-dpdf', '-r300', '-fillpage');
disp(['Saved: ', forceFilename]);

% Optional interactive highlighting
if highlightEnable
    highlightCurve(allHandles, data);
end

end

function plotWorkVsDisp(data, mo_er_number, resultsFolder, highlightEnable)
%% Plots Work vs. Displacement with failure highlighting
%% Saves PDF to Results folder
%% Optional interactive highlighting based on dataset name or index

% Create figure
fig2 = figure;
hold on;

legendHandles = gobjects(length(data), 1); % Preallocate for legend
legendEntries = cell(length(data), 1);     % Preallocate for legend text
allHandlesWork = gobjects(1, length(data)); % Store curve handles for highlighting

% Loop through each dataset
for i = 1:length(data)
    dispAdj = data(i).disp;
    forceAdj = data(i).force;
    work = cumtrapz(dispAdj, forceAdj);

    % Determine color based on work failure
    if ~strcmp(data(i).workResult, 'Pass')
        curveColor = 'r'; % Red for failure
        failLabel = 'Fail Work';
    else
        curveColor = 'g'; % Green for pass
        failLabel = '';
    end

    % Plot curve
    h = plot(dispAdj, work, '-', 'Color', curveColor);

    % Store dataset name
    h.UserData = data(i).datasetname;
    allHandlesWork(i) = h;

    % Add to legend if failure detected
    if ~isempty(failLabel)
        cleanName = regexprep(data(i).datasetname, '_\d{3}\.Dat$', '');
        legendEntries{i} = sprintf('%s (%s)', cleanName, failLabel);
    else
        legendEntries{i} = '';
    end
end

% Clean up legend arrays
legendHandles = legendHandles(~cellfun(@isempty, legendEntries));
legendEntries = legendEntries(~cellfun(@isempty, legendEntries));

% Add reference lines
plot(xlim, [260 260], 'r--');
plot(xlim, [126 126], 'r--');
plot([0.7 0.7], ylim, 'r-');

% Add labels and title
title({mo_er_number, 'Work vs. Displacement'}, 'FontSize', 14, 'FontWeight', 'bold', 'Color', 'k');
xlabel('Displacement (in.)', 'FontSize', 12, 'FontWeight', 'bold');
ylabel('Work (in-lbf)', 'FontSize', 12, 'FontWeight', 'bold');
xlim([0 1]);
grid on;

% Show legend if failures present
if ~isempty(legendEntries)
    if length(legendEntries) > 10
        legendPos = 'northeast';
    else
        legendPos = 'northwest';
    end
    legend(legendHandles, legendEntries, 'Location', legendPos, 'Interpreter', 'none', 'FontSize', 10);
end

hold off;
applyPlotStyling(fig2);

% Save PDF
currentDateStr = char(datetime('now', 'Format', 'yyyy-MM-dd_HH-mm-ss'));
workFilename = fullfile(resultsFolder, [mo_er_number, ' Work_vs_Displacement_', currentDateStr, '.pdf']);
print(fig2, workFilename, '-dpdf', '-r300', '-fillpage');
disp(['Saved: ', workFilename]);

% Optional interactive highlighting
if highlightEnable
    highlightCurve(allHandlesWork, data);
end

end



%%
%%Changelog - V3.0 - May 2024
%Removed close, clear commands from beginning
%Prompts user for 'data' folder directory
%Moved parameter definition below file path and data extraction
%Modified path list commands for error-handling
%Changed definition of upper/lower limits of displacement gates
%Added work value limits
%Added in calculation of work
%Modified data structure to include new work values and pass/fail criteria
%Updated f-d plot for readability; add export to PDF step
%Added w-d plot; export to PDF
%Updated pathlist function to match updates to path list commands
%getCSVdata function array preallocated; additional error-handling
%Created pass/fail function for clarity/readability
%Added preallocation/error-handling to writestructure function

%%Changelog - V4.0 March 2025
% Changed force, work gate values
% Updated output CSV to evaluate total pass/fail
% Clarified user prompts at directory selection and Work Value CSV steps
% F vs D and W vs D Plots printed into working directory selected by user
% MO/ER Number appended to printed graphs [File name and title blocks]
% Graphs printed in landscape (better viewing)
% Prints summary CSV to working directory
% Summary CSV uses MO/ER for suggested file name
% Corrected error in summary CSV; no longer repeats data
% Added error-handling for datasets that START wth data over zeroed value

%%Changelog - V4.1 June 2025
% Corrected zeroing logic and output graphs
% Linked curve colors to legend colors in force vs. displacement plot

%[appendix]
%---
%[metadata:styles]
%   data: {"normal":{"underline":true}}
%---
%[metadata:view]
%   data: {"layout":"onright","rightPanelPercent":29.1}
%---
%[output:7d801925]
%   data: {"dataType":"text","outputData":{"text":"Processing: MO31456\n","truncated":false}}
%---
%[output:51a748f4]
%   data: {"dataType":"text","outputData":{"text":"Path List:\n","truncated":false}}
%---
%[output:5daf1833]
%   data: {"dataType":"text","outputData":{"text":"    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_336-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_336-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_337-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_338-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_338-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_339-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_341-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_341-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_342-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_343-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_343-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_344-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_345-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_345-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_346-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_347-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_347-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_348-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_349-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_349-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_350-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_352-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_352-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_353-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_354-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_355-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_355-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_356-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_357-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_357-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_358-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_359-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_359-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_360-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_361-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_361-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_362-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_363-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_364-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_364-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_365-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_366-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_366-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_367-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_368-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_368-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_369-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_370-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_370-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_371-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_372-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_372-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_373-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_374-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_374-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_375-03_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_376-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_377-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_377-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_378-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_379-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_379-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_380-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_381-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_382-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_383-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_384-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_384-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_385-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_386-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_386-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_387-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_388-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_389-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_390-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_390-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_391-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_392-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_392-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_393-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_394-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_395-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_395-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_396-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_397-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_397-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_398-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_399-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_399-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_400-01_001.Dat'}\n\n","truncated":false}}
%---
%[output:5d53d980]
%   data: {"dataType":"text","outputData":{"text":"Flagged curve report saved: C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\Results\\MO31456 Flagged_Curves_Review.csv\n","truncated":false}}
%---
%[output:29c98ef4]
%   data: {"dataType":"text","outputData":{"text":"Pass\/Fail Summary saved: C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\Results\\MO31456 Pass_Fail_Summary.csv\n","truncated":false}}
%---
%[output:4fd55cdd]
%   data: {"dataType":"image","outputData":{"dataUri":"data:image\/png;base64,iVBORw0KGgoAAAANSUhEUgAAAa8AAAEECAYAAACfsLssAAAAAXNSR0IArs4c6QAAIABJREFUeF7tfX+IXcd1\/yQhRjLBmEhYqkO9TyEguf\/IaRxHRcJa5Y\/ahdSkTqlaS7ArCChRmoDANA2JtLtWQvC3poKkqq38syuQ2sjgJJQGIv8RPaU2lfrDlSAUO4Tuk+rGqyAbEYIlEhJ\/OfPeuXve2Zk7c+999707732uEZbumzt35jMz53PPmTPnvOudd955x+ACAkAACAABIJAQAu8CeSU0WmgqEAACQAAIWARAXpgIE4XAa6+9Zvbu3WuuXLli+3369Gmzb9++DIOXX37Z7Nq1K\/v3Sy+9ZHbu3Jn9+80337Tlz507l9175JFHzJkzZ8yGDRv6sLx165Y5fPiwOXnypL2\/fft2c\/bsWbN169Y1mHO7duzYYY4fP27Wr1\/vHJdjx46Zo0ePmqeeesocOXIkK0Pv379\/f98z+n26Pb52T9SEQGeTRQDklezQoeFlENDkdfDgwT6yYHLguiV5aWLT75dEqImCy7oITJbV7ZHvkG3X5KXbrcnS156895XBF88AgWEhAPIaFtJ4TyMQ0OQltQ+XVsXkFUMckpi4PHWatK377rsv08IkyYXIlEHT5CPJi3+7ePGiV7NjzYyf0+1zaYONGDA0Agh4EAB5YWpMFAJSaG\/atMm8+OKLRhMU3b9+\/bo1LfJvrNn4NBWfOc9FPlyn1OTIlEkk56tfmwUlecWYHLl92gw6UYOPzo4VAiCvsRpOdCaEgCSvQ4cOWbJgTYgJ4m\/\/9m\/tnhb9IWH\/+7\/\/+06tSb6Lici1jyRJSpIO3SdSofe++uqrdq\/NRV6sEdL7Wq2W3UPT9ch9Oion2yE1M+4zlYHJMDRb8HuTEQB5NXl00LaBIyDJa2FhwczNzRl2knjmmWesM8T3vvc98+yzz2bktW3btsxJw6e5cL2bN29e47whtSafkwQTnItQpNb0wx\/+cI3DhstZQxIY\/V07mTCwILCBTzFUOCQEQF5DAhqvaQYCkryWlpbMc889Z2iv6MSJE1YLousb3\/iG+cIXvjAw8uKe55kWfeTF91nTctXB91iDlHt3dO\/RRx\/NyEvveUnTaDNGCK0AAnEIgLzicEKpMUFAOyo8\/\/zzmSbDLuhkWmNNZRBmQ4YuxrQoNSGXI0Zob43fJR00nnzyyczsyZqjdADRxwXGZKjRjTFHAOQ15gOM7vUjoMnrxo0bfee6tKZS1mGDyUOSUVHy0p6IeizJBPl3f\/d35i\/\/8i8zLZHPpIXIi+rSGhvmChBICQGQV0qjhbZWRkCTF1XIh5bZ1X3jxo1r9rgkkeSdDdOehNJ9Ps9j0WU2jCEvIqm\/\/\/u\/t9ojt+vtt9\/O2q+dUbjMtWvXsn7DA7HytEIFI0AA5DUC0PHK0SGQd\/6KnSmoddJsyNpMXYeU6X15DhsSLZfZ0EdykmRdZ9ioXjhsjG4u4s3VEAB5VcMPTyeGgOtwriYEKeirhIeSpjn6e154qCrkRXXHHHbWB51BXIlNXjS3DwGQFyYEEAACQAAIJIcAyCu5IUODgQAQAAJAAOSFOQAEgAAQAALJIQDySm7I0GAgAASAABAAeWEOAAEgAASAQHIIgLySG7LhNDh0xgieaqvj4Mqlxb\/qvFt5noxVR7bOuqu2bZjP09k3umSS0WG+H+8aDgIgr+HgnNxbQF7xQ5ZHXlSL77zVoA8Hg7wQNSR+1qZfEuSV\/hjW0gMkK4yH1RdvUB5qHkb8QJAXyCt+1qZfEuSV\/hjW0oOi5KW1Dy2sZWikTqdjY\/GxSU0fnnUd5tWaoDbHSRBkfVK7cfVJpxMpYw7NC5arYxzK0E2ybRo\/3T\/5DuorhYOK1epcWnTo8LUrdUtoDGSsxP\/5n\/\/J2shzQfZRz4\/YugmXD37wg2b\/\/v22\/9zOO++8Mws+zHMh71B4LYsGlQ4VAZDXUOFO52Wx5KWJR\/ZQCmCXaU0HwZXPSsHjC8uURzQ67T3VrYnkO9\/5TiYE5buLElgeeWkcXXETfWbHEH7cZldMQ50dmlKf+PD1mYglgcWMga8fNJactVq2wZVR2jcOeaZZ6v\/Xv\/5186Uvfckm6gR5pSNnqrQU5FUFvTF+Nm\/PSxILE4K8J5\/VUdn11zA\/LwWlJINQOo\/Y5JDyy1y3ibWAWMLWw55HXmzKW1lZMWfPnjWavGSWZi3MXZi4SD0voDDj68r15YuYT\/07fPiwJQJ67vHHH89NqaLrccWIdN0rU3do7iFS\/hgLJdU1kNfkjHWhnsaQ13333dcn5KR3lxboPgEfEjYhxxHfXpI2HRJpUPR4melYmwzL7ktVIS8K+qu1Chchu96hc3LJpJN5dfBE0LnKQh8CWnvjerRZ0KUxuu7Rcw8++GAW3d41QfPqzotTWXYsCy0SFB4pAiCvkcLf3JfHaCG+vSVposvLAByTEDFEXnl7X9J0yPsksrzP5Ona78kbqapmw5iI7z6Sl\/dd5JUXCZ\/Iatu2bc4I+rK\/sWPgamPoXoi88uYPyKu58mMYLQN5DQPlBN9RlLx8Dhp5wodgidW8qCyZ3bZu3RqNJveBtK1Wq2XNYHnu6XkOBWXJS0eL9zlscP2aULVJzke+riSa0iTp2xdzmS11X2Pmgm8sY8krNL6uDwSQV\/RSGMuCIK+xHNbqnYoVWEX3vLSm5Nrzko4VciOeny3iEi4JSWpUPq0vT4vyoep7Rmosvj0nl+bjahu\/o8iel6tuqYnlZYn27TvmjUGIqNisLMvJ\/bSYuuX8iUlvU30loIamIgDyaurIjLhdseTlM3lR80N7H1Qm7\/ki3mg+uKSw1sQZMqnRflRMnq08TzhqV+iQst574764sjC7+ukT+lKrcj1XxCOxiLeh1MJjCK1I3bHkxf0d9EHwES9LvF4gAPLCdHAiEEte\/LAW4CEzonypa+9JCx0t4GLd2UNamq5Xe0NWJS+Ng689msD0vpvUhAg7Puclhbmrbv1xQLjSOTs6J+V7lup3nZEKjUEMUfnMi7F1h8jL1V\/OhI2lPl4IDIW8tHBybYjrSefaiNcTHF9V4zUZ0Rs\/AmXMmcATCIwzArWTl8+jy2dKkWBLAvOZFkBg4zw90Tet2eZ5VwItIDBJCNROXjrSQV6IHia0V155xezatcsZ+iXv3MckDRz6OlkIQPOarPFGb8MI1E5evOh8GpLLs8p3wJS6w+7S0g2aCHLDhg3h3qIEEAACQAAIjAUCtZIXk9DFixfNoUOHrNcVXdJk6DroqgmNDzLK6AhFHQrGYrTQCSAABIAAELAI1EpeeW7QecFEqWHSc4kOmEozImlZOmZckcOrGHsgAASAABBIG4GhkRdvNOugrb7wNIMiL3IL5os0N1xAAAgAASDgR2DdunVJwFMrecWYBF3x2LTZ0KV5xZgNibgOHDhg2u22HYzZ2VkzMzOTxMAMspG\/+tWvzFtvvWXe\/\/73mzvuuGOQVSdXF7BYHbKmYHH35cvm5gMPjHQuNQWLkYJgjCEcKAMDbdU0ncSGTl7aJCjDw7An4aAcNoi09uzZYxYXF21sO9K8JlH7unnzpvnxj3+cxISse\/ECi1WER4oFWURaLduYu\/\/kT8zN737XGLpHf6an654Ga+ofKRZD763\/hYTDT37yE\/Pwww9PNnkRRDoB4LVr17IUCOyB6CvDDhoyFxMTnCvZoB4SJq\/l5WVLXpN60YS8fPmy2bFjR+MnZN1jBCz6yWtk84JIamHBmMVFY\/bs6f7\/wIHu\/0ewVjEvuvMiJRxq1bwIjJh0D74yVQ8pg7zSm5Agr7oRaAh5UTOYwMisT4Q1IuJKTWjXOUNAXgpdHWXDFZeujvBQIC+Ql17oKS3OOoXUSAU2kRVpXXT19qP7TIW7dxszP1939\/vqx7xIT1bUrnkNdQaql4G80puQdc8XCKmGaV5kKmSP4OXluoffWz\/mRXqyAuQ1suUyvBdjYTZIYA9v2INvGum8IMLiPS7a82InDTIdjuAaKRYj6K\/vlSnhAPJq0MSpqykpTci6MOB6gUVDiJz3uWiva8sWY+gIy+xst3EJO2wsmSUza3r9qHsy11B\/SusD5FXDBGhalSlNyLqxAxYNIS850ExeQ97nkk0YxLwg4jpgDphFs5gsgQ0Ch7rXMNcP8hJI\/\/rXvx4W7kN9z+3bt62r\/AMPPDDxrvLAYnXqNQYLNhvOzQ11XciXDQKLLWaLmTbTlrxSvQaBQ5G+v\/e97y1SvK8syKsHBxHXCy+8YCh1Oi4gAASAABCoHwFKf\/WpT33KlCExkFdvfN5++23z+uuvm69+9avmjTfeqH\/U8AYgAASAwAQj8OEPf9h8+tOfNlu2bAF56XlQxFWeyYvCVYG8JnhFoetAAAgMBQGycp04cQLk5UJ7ksjrYx\/7mNUa3\/e+9zkn3o9+9CPzxS9+0f72Z3\/2Z+Zzn\/ucDdIr78vf6O80sZ5\/\/vm++j7\/+c+bJ554wlBgZAp0LC\/dBlcZLr+0tGQojc0\/\/MM\/mG9+85tr2hz6Pa+tPiy4PU8\/\/bSN3ea6fvnLX5qvfOUr5tKlS8EFLOuhgKYaL+4DVeSq19UOPR7cCMad\/52Hbd4Y8fM8B\/Q401fwM888Y+69996+\/v\/sZz8zTz75pKFQa3oO0b\/z2uMDUr\/LhaF8lvHU75LzmcrrtuYNZGgMNV43btzow8FXN48Bj6ecC65nfOtAl5Vzm5\/hPoT6XWR90ntD64TWLQU6p7lC\/fzOd75jZRDJFVoL\/\/7v\/27n0l133eVcUyCvnJkJ8uoHhxeSXOxaqPqEGtUkJ78WICHCkC2Rgti1aEO\/awLUQk8LMy3wQ4uyDHnROyTxaDwkzj6C4HbqMdHElUdgeWPkIgKNnW8cpWD04esjXtcS9WHgIzD5Tjn3fG0JCXKfcHa9X7Y1pl4uL4X2qMmryPrk8QqtkxB50Ycv1+GaGyAvkJdFwPVFpoU8L7yPfvSjmealv5p95BX68tdff5\/4xCeshqYFsV7EmrxCv3OfZHu0wInRPOS0kcKpiADWi1sKVY2XxIH7mEe6si6tcXDdIZLzaUN52PH4+zQMiVXRL3+JuZ5n\/JXOX\/FsJaBnNNHJful5x3ObnnNZDrgNer388z\/\/c6Zx+qwUsVqda\/75tMY8rTD2txjNK3Z95r3TtU6kheTf\/u3f+jQvIi8eZ5rr+qMQ5AXyCpKXFnZTU1N95CWFqIu8pJDmvGBSgLgmtRZyUjjQ++gPmThZAMryrt\/lMOuvSE0CMSZHWV\/M4ndNM36OSIRMJXKB8m+MFxONxN6ldeZpvpq4pRYQGiOX0KZ7Gru8L2X5kUR\/j9VQY4SwixR9GkCeiTJPWMp2uD4A+B7jyh9g9ByPY4zmxfNPkmAR8tIfcPKdZcyGMevTZbrX4+ZaJ3SPslX4zIR54wryAnkFyYsXg9a8WHgRibh+4y9XmqAf+tCHrK3\/M5\/5jN0v8pGXi4xoET\/33HP2y\/anP\/1p9nf6ytblfb+7yIaSjfLeDLfVZ47yaVQxZOGbYnIxEwlQW+Qi3rhxo7ly5YohbYDJ66GHHnJqpPyOPC1QE7zULEJjpInAhR2VcZm3XGY60syoz5xqqIjGqvGUmqDPHE3P\/OIXv7AY+8hLtj20h6SJivbyNKHRWD322GOWpHncQuTls4DEkpfPvMh9rkpevvUpNV3XfK+yTlxkTu8AeYG81pCXDxKeuHIi\/vCHPzQf\/\/jHreZAv1+\/ft1qZXS5zC4ssKUACS1YLdjyvsbovXm\/S7PW97\/\/\/SwzNrc1z3HFJWBd\/YnRFKiMJK\/\/+7\/\/syQlN66pDOWso2zhTF7kzUrknycEfYtd981HGL4+hbDL24vj8fbtv1FfyxKY1Bp9Zmaamx\/5yEesk4+LvPJMi67xdGkReVqbi+yKCPm8PS9NTFKr1e285557MsesWLNt0fWZh1cZxxyfZQPkVRN5\/fa398XKsJGUe\/e7r\/W9N09o+\/ZWmKBIKJBAJcHxT\/\/0T+ZP\/\/RPG0leLKBIoyGyoksTrUsASfOeNHXl7RPGDKpclEykpJGQ7f+Tn\/ykFbL\/+Z\/\/2adpVSEvblPoK9hFXjHYMR7sLUZ7Fiy0eQ5t2rTJ9ocuLTyLeGq68PXt7bHAjNFeYse0bvLSezwx5CUx8XlQjoK8YjH1rRkf8YO8aiKvW7f+yty61XUtb+K1fv3TZv36\/5c1rcgE08Lv6tWr2decz5zEL4rVvGLNXy7zjk\/z0hvhISHObXYJZfot9mvaN\/5SAH7rW9+yZlW62LxFfaNLOq5UMRtyO0IOJq4xKoudHgvWzKVwjh2H0DqSZjv2ZOMPFSLSGPKid+hymjiIDKkfWgP2OcIUmSu+OmLanqf5sqY+KPIKzSE5VlXXCcgrNPMdv1dxlSfN6ze\/+d0Sbx3OI+95z\/8aqX1VIS\/5hc2t97ks533VS0+xPNNfWbNhyN2YzFZ0aaHkI68YgZI3mvrrfW5uzpq16NKaSlmHDflhEbtf4RqjGOwowoz2EI0hLx++RbDTe07nzp0zf\/zHf2zN2a6L8NSu2rxvE0NeWiOmc315QjpWgPtMjzFzzXVEZBBmw6oOGzFtzxtrkFcJTqhCXiVeN9JHqpKX\/uorQl7Ucb3I2GXZ5SJbJ3mRUOID2HlmrVAbYgZT95mdWehZ7bHmcpWnclLzlKYifp7K8KFhNp\/Jci7NtSx58SFTcuDh\/SttNnS5tPvMsjECTc4z6Vj04osvWiLNIy8yAX\/2s5+1HwwuzSRvD861Xnx7jUU0L58WGkMAej7Jsa+ieRVdn3LcBrlO9H4ZzIY5KwTk5QbHt8CkUCxKXkUOQYYWROh37lVIUOjeS0FfRlvQ9fkImwSudnAY1iFlKahiXMqpvPZadEUfkUTgc9oo4rDhM5HlRdlwEcAwDikXIS\/f3I0hrzxnmKrkFbM+87YE5D5ozIedLANvw6KIGWNAXsXIi0rzRCtKXvRsbPiZEDmFfg+Rl+wHl9UayiD2aWJMOnn7KNLLjtsZculnTSSPmGI8KPP6r9vlapMmjSLE5RJsdK9seCg970Lu7PL9sq957481G8q5V+acl2wP9YP3Upk8XGZknzefXv2h9emaN1XXCc55lSAuemSSyKskRHgMCACBASNQNMLLgF\/fqOqYMKlRiLBRYGhAXgXAQtEMgTzzDReq6hY+rnADu9Vzir6AtOM69q5+8XxAbMOCow7yKggYilsEIIDLTwRg18WOcQhF+iiPdBpP0jbEBz7wAUSVLzpcIK+iiKE8EAACQGA4CMDbMAdnkNdwJiHeAgSAABAoigDIC+RVdM6gPBAAAkBg5AiAvEBeFoG82Ib0OzIpr2b7dbmo8zQq4ogRcrOWUS2QSXntQo09GM9PxpyViikjWxIaQy4bynOme6cdFUIRTmL3xspElee2hVzldR9C6ySUjBKZlCt8H0yS2TBEXpLA5BkdZFLun2BlyUt\/IOjxGNYhZfnevLNgvvN8vnnU1EzKcvTkvI6Jfu4SzsikvIpoVfJCJmWQVxQCeeGhZNgdCh6LTMr9kBYJUur7aqf7yKT8MxucmOIUhq5BZVLm9xRNiaLXCzIpXwoNWV+qIrbksGwhzRGZlIMQxheYVM1LmyB0lAdkUu6fQ7ERCnxmFWRSjl+TvpJ5kRi0BuDSqmLKyHe7Ip\/oKBrIpBxeJ4Q7MilXn\/9ragB5dSHxaV70G5lJkEnZn3wzb1pK0kMm5R+ZUDZeH5bybFiZTMoyikMo2zK3wRXuSRMaMimvjliVMFGIbViC3CaVvHxQIZPyWgEbEwfQh6ckL2RSHl0mZWm6ysu27DL5uvbyXJkQYmMbFg0WLc3NrlBKMfEzQ5YDZFIuQR6jfqQKeSGTcn+0cR7LvMjTpMFJk6XviysUeNf3e0w2YGRSXk1PI7WYGOxSzKSs4wjGehu6BL4vFxfN\/aLkhUzKq9If+bxKMGEV8kIm5WrkhUzK91oipwuZlOMWb9FMypqQfdmWkUn5Y1mm9NiEpq79wSLR+mOexzmvnHVRhbyQSflXfXme8jSvoplay2peobMyyKTcHaWyyShTy6Qck21ZJqzkOUwaKTIpb8mSnIbOmMVqs6E9TU1+IK+ayCvuW7E5pZBJubvngkzK5ckrtUzKseR16dJaN3BkUv6ozTju2t+TUi30oRkjAX37yiAvkJdFoCp5UR3IpByzFFfLIJNyP15FElIOKpOyHrEiWkLsIeUie17IpLx2DcHbsJhcsaWrmA1LvG6kjwyCvKgDyKQcP4wxnmDIpJyPpzQFl82kLN9QhLykiZX+jkzKT5uHH36477B9FRd5whSZlOPlSV\/JSSKvkhDhMSAABAaMADIprwKKTMolJxfIqyRwE\/4YEiqWnwDADpmU5exBJuWSawnkVRK4CX8MArj8BAB2XeyQSbmLAzIpl1xLIK+SwOExIAAEgEDNCMDbMAdgkFfNsw\/VAwEgAARKIgDyAnlZBEL5vJCMEsko5VLxeZH5XNj1AVN5rILqjcmfpZfqoJJR+kyVocO31J5QMkq9rkIekdxHJKM8YZCMsiSr02OTpHmFyIvwYAJDMsquS7DrQjLK1VBCEp8mJ6P0JU0MkVfonJcmaMYjRGBMynfddZehCB90SDoUHSbUVn532UzKPvmQ99GBZJQVyKfqo5NKXnohIBll\/kxCMsoThuIC0hVKd+86txOKau5Cf5DJKGVUeUpNH3PFJKPU\/aJ6n3nmGXPvvffmapouV\/mi589i+sBlYvDXZThXWZGPNdc6QTLKIiNVoCzIqwsWklHmT5qYxe+qgZ9DMsoCi9JTtGwyyrxzRHmtCiWjPH78uDl8+LAlKmlyj0mh44ooUYS8tJYmtd4ymlfR2KM+3FzrpJHJKF9++WWza9cuZz+2b99uzp49a7Zu3Vp91tZYA8irCy6SUfpzTVWJIIBklL8yrVbLzrEioaH0kq+SjNJl2guZ9eQHnSSGvGgo9EyMhh7KnRXaG\/SZF\/m5quRVJqq81Mjp7ydOrGrqMeJ7KOGh3nzzTbNv3z5DAS9jr0ceecScOXPGbNiwIfjIrVu37NfMyZMnzenTp+27+NLvfuqpp8yRI0f66tSE+tJLL5mdO3d63zup5OUDBMkokYySgrHeuHHDfP\/73zczMzN2qrAw8jlrUBkWnnnnuMoSmNxb0WasUKJJX3tCBFY0nxdhwM\/k1Y1klGulj8+yMTBvwxjykM06duyYOXr0qL0VS2CSfCR5+UhTEphPE8wjsCrkhWSU1fJ5SY1PC7VQpGoko1yyVg0fGYS0RZdpa1yTUeq+yrkT44wQm0lZEmweSfsSWuY5bLjaqTVKbuc999yzJjdXyOwd0gZDHx1F4qa6PpxrT0ZJBPLlL3\/ZfO1rX4vSoqTGFPOcJihJXqS57d+\/3xw8eNCQrfmVV16xJksmxTvvvHONxsbk6dLQuG1VyAvJKKuRF5JRIhll0BSjChRNRumrXwvLubm5vi0OIovr169bj9MYs6EkrpDZz2d6jNnzytN8B01eMSZQxjc2i3TseCwvL9uiA9O82KRHlRKBrF+\/vujcyy0vNTUqyOTlMiXKe6RZbdy40ezdu9fWz3ttNIno3ubNm71myyrkhWSUSEYZWgD6i1cKSTYtbdq0qS+T8tTUlM2jdMcdd9hMy9o7TmtVV69eLZwFd1KSURJ2ZPrUThUx5BWbjFKaJUMaCs2XkOaVR37yXTw3YjIXhDSvqg4bMcSbt1aGonnRHhTtIR06dMjuR9Fm7CCIjInm\/vvvt3389re\/7SQvNgFqQnvwwQfXEBXXKQlNA1iFvEKCq2m\/F1HtXWan2AOjPm8rX24rV7K7smbD0FkZJKPszsqy5JVaMko6Q\/X4449bDYr3yn7+859HubPHJKOUpruQxsXyILTnVcSUSXWya34VzUvOCa7nox8do2SUbNYjwqJJ8elPf3og5MVEdPHiRev19txzz\/U5bEhzoty\/Yk2NNDRqkzQjknMIP7eysuL1fAR5uSnWt8CQjLLYJ4mPsEmr0g4O0hEhzzxELdBOCz6nBJ8gjHHn9s0B38FUqXX42hOjmTDCg0pG6Tt8G3N+KXRIueg+FfUNySjXrqHavQ2lthOzhGOdNHg\/i0iIvpK0t+EwyOv8+fOWAMnE6Lt++9vfmtdff9228Y033oiBoFFlqmpe3Bkko4wf1hiTDpJR5uM5iGSUmsBiiItbJQlMehGGItbkaVBVznnJ9pCW9K1vfcs8+eST1sxMXqEuM3LIbMh91X3SfXB99IScg0KrZWjJKPPOdulGxpAXExM9SyTmcrxwkZc2G7o0ryJmQ2777Oxs5h6s+0OTg\/bWUiWv0CTC70AACAwHASSjXMV56MkopQmxyp5XiAzJu\/DrX\/+6+dKXvtRnShy0w8bi4mKmefm0r7ffftuaa0Bew1ngTX4LclKVHx1gh2SUcvaMLBklazdXrlzJ2hOjcXHhGPIicqSNYukqf+3atT4HDZfGxubIulzlyy9fPJk6AhDA5UcQ2HWxQzLKLg4jSUYZIp5QdAvX9PdF2GjiIeXyyxdPAgEgAASAQAiBgZ3zki\/KC+OkDxQXOQ+G8FCh4cTvQAAIAIHJQKAW8mJNiM586fiCTECdTic6puGohmKSXOVHhTHeCwSAABAog0At5MUE9YEPfMBLXtTYKs4cZTpb9JlJIq+Qay8yKSOTslw\/Tc+kHDoLJ928dVmd9TlPbvhc5fkZZFL2J23VEU74kDu79Y8skzLveeno73x4uMyeV1HyqVoe5NWPIDIpv2bouITvIC6hVfaMED0rPxDyzh6FBHOVQ8ryvTFnkXSEdN9H0LAzKbPgo9BProv75sMyhsBCh5SRSTk\/43iIvCjBKWPsOsA+MM2raDqUIl6HVUmo7POTSl7IpPx5G08wNqRPkSClci5q4Sffp73uJCH5DoL7whHp2HK+g8\/6nb7+y3KavJqYSZkxd2mLvkSr9Exe3ilkUv5EX8zNS5cuBcVsYzMpg7zeHtsIG8iknL8uYyMU6Fr4OWRSDsq9YIHc0oBCAAAgAElEQVQi8S7lV7wraKwvHJFsBDIpb8niJroCRLsGzLVO6N6OHTvsh4LLTDi0CBvBGZZYAWhe3QFDJmVkUualywKIHK7YJCc1FFc8P6nBSc2MtLa6MynrdmtzYNlQTK5I58ik7BfwVcJE1R7bMDFeimrupJKXDxxkUkYm5dQyKdNcDiUn1SlRYgITu7QIXzoTTaDIpDwbJX9DHx4D2\/Mq1JpEClchL2RSrpaMUmp8yKT8ROYIwik88hwKQmav0FewS3inmEmZxYxPI\/LtVdZBXnJ\/E5mUv1mIAYaWz+vcuXNRDRt3hw1kUq5GXsikjEzKUYJEFAplIc77CMrbB9OmUGRS\/mafNhtKZdP4TMpw2Oh32EAmZWRSDglfZFL+iiEvNfbc4\/M95CIdulxmOxd5hVL9xDhsuMgLmZTjHTYan0k5NNlS\/L2K2TC1\/oYWuewPMilf8u6jFBl3LYA\/85nP2Ky+dLFZ8BOfWOuSLIWp9PSSrvL8PNXF2XTZcUKWc3mKjUMmZcphtby8bEL7UJrwCK+vfvWrWf4rH5Eik\/KYZVL+8pe\/bL72ta8ZylQce5HGVua52PqrlAN5udFDJmVTSlvQaCKTcj8iIfOTLB2bSTlksqrzkDIyKQ9mndTubajNhpRryxf+SWddbur+F8irGHlJJwufR1XeZngoUyu3psiZnrwzKHmOC1rw6HpCTg8xH03IpPw5q+HQVYS4JLahTMoxZ\/DqCA8VCrcWE70kdB7NNceQSTlm5XXLvOudd955h4sX3fei55pKXNS2SSKv+CFHSSAABOpEAJmUV9EdeiZlenVePq\/t27ebs2fPmq1bt9Y5ByrXDfKqDOFEVoCEiuWHHdghk7KcPSPLpFx+CjfjSZBXM8YhtVZAAJcfMWDXxQ6ZlLs4jCSTcvnp25wnQV7NGQu0BAgAASAgEUCEjZz5APLCYgECQAAINBMBkBfIyyIQ8o5CMkoko5RLpQnJKF17IzqXWYwnYUwZn5gIJaPk50KpYnT9eq8nz+2eno2N7O46nxbjkemSEaGUQaG8d6F8XiNLRtlMri7WqknSvELkRcghGSWSUfIK8uUUG1YySrmSJflI8oo5wxVTJoa4uIzriIh8R0ySSy5\/1113ma98pRuFZNTk5RvXPAKrSl5DS0ZZjBbSKD2p5IVklEhGSSu0yckopQSRQlKSV0yiyZgyLmkVk4ySntPZlGPIy+UqXzXEUp7EjdG8dBlX5JeQVG9sMspQw1P8HeTVHTUko8yfvTGL31UDklF2tYoqlyYHV8ZpScI6WkNMbENX+0LJKCk8FQt4ev6tt94y73\/\/+7OwXxS6yneVzTGmtWL+tyTMMmZDF+mEAgXkzXfZnsYmo5SHlvls13\/8x3\/Yfu3bt6\/KnB3KsyCvLsxIRolklLzgmpaMUpIPnRt1kVdMxPii0SxiklE+9NBD5rHHHrOmP\/r7E088ESQvX4zRWM3LZ15kAq9KXmyVycv64BLOVSLS1B4eSjdYH1Jm8iI75tGjR83p06cbT2CTSl6+LwMko0QyyiYlo5TmNR3l\/ec\/\/3kWkFgSkwxPtrCwECwzO+tOnFg0GWUoxiKvOZ+Qj4mT6IpGEROCLGQ5CBFqTGivmBxpPrnja18t3oYcu\/DixYs2kgZdX\/jCF8w3vvENc99995nDhw8bSiN+5syZQkF8h6JuiZdUIS8ko6yWz0tqfEhGiWSUeu1rQc2aDWteqZMXOX6ws4ZcCy4Z6Nqb9O213XPPPTZq\/vve977MQ7Fu8iqSsSLPRKv3C2shLzYX7ty50xw5csRu\/DJ5kWp\/7NgxGz5qnMkLySirkReSUSIZZd7HKgtc\/rDRe1A+8pLmN5\/mpU10VZNRUj9iNa9QQs087z6f5yS9nwX\/oMiriNkwtu++8a49k7J8cZ7mReX27t1rduzY4Y06P2wNy\/e+qprXb37zu03pypp2vOc9\/2ve\/e5r2f0iX0cu04YO61MkqnzRDeHQZrHv95C7MQlCuiinlmuTWydLjN2HiDWHzM3NZfE+Gb9NmzbZvRLWKKampgyZ7qgtrrM9emyuXr265ks7JHjK5vN6\/fXX+9pKzhh6LK5fv27bLzWLosko84Q0Y03YfOQjH7F4VnXYqJKMktsTK8B9+cdi5ppcgzw3BmE2LLo+9XyPaXueoBwqeVFD8gLz0u8vvfSSIc2syVcV8mpyv1xtq0peWqAUIS9qjy+3lTafUNk6yYv2TjQ5SK9ANuWE2hAz\/khG2d1DdOGbh18seVEdkvjp3zrRZJ3JKGUfipIXPXvixAnDyTBjCEDPJ6qDE5FW0byKrk\/Z70GuE6111mI25Ma7UqQ0OQWKXjAgL7cIQTLKwSTZQzLK\/vkVs\/HvIzWXuS3mAHJMmZDmLH\/3fbTFklfIapBnNswLalyVvGIOKbs09qJatQvroXsbxnx5Nr0MyKsYeVFpX+QFrgnJKFcxjTHp+PZA5NewHCUfAegN\/JjICHll8lyfdWQFV5t0e6oQF\/Xfh1NM6KeYMjEE5iMu2b6YQ8pVznkhGWU8q\/Qlo9SPkUPGv\/zLv2R7W7QYaL+L1OGmmwypL5NEXvFDjpJAAAjUiQCSUa6iO5JklERc+\/fv78uULPfBcM6rzumPukeJAHJSlUcf2CEZpZw9Q09GyXtd1AjtDs\/a17h7G5ZfvngydQQggMuPILDrYodklF0chp6Mksmr1WqtcYdnN\/pxP6RcfvniSSAABIAAEAghUIu3IRPUyZMn17jEs+nw4MGDY3nOi9ys33jjjRDu+B0IAAEgAAQqIPA7v\/M71n+CHG7e+973Fq7J67Axaee8fv3rX5sXXnjB0NcALiAABIAAEKgfgVdeecX8+Z\/\/eakX5XobTtI5L0KPCIz+DOs6ZU6Zpd5\/bdO2f3NeV1vGzC4a07pqzKI70KihMu3p7h9jTMtMGTN9wXSWdndtz609pt1qmaXpljGdlmm1jDG726ZjOvndPTVrzNJM993T7W7ZGUc7F+aNaXffZWZPdctOBeoeFtANfE\/LdP+jcR\/IReNkB75jx7XvorlB11THvnPaTJsZM2Nu3rxpLq1cMp1Wx1xcd7FvLnD75sycuWqu2nb2zU+qc37emM6Us\/nT08bMzQ2kZ0OphLCgrZBt27aZdevWDeWdTXzJsHEgjauM1kXY5ZJXE8Et0qYirvJF6h1EWSKNLWaLmTWzhgQE\/X3N1Wl1iYOIYXbJmMUDuWWIkOjPzIwxHEy70zHm8uWb5tHP3m9WHj1olqbmzalTxtB9KkvtmJ0xZmae\/tb9b8Es9L+H23GhR44kIInApi+sEho9MT9nLIku9QSpr82DALBhdbCw3212W4K4YC74P0aG1XYaDyI1Gr\/eRWM+PdMxnavGtKd6HyHTF+xcoHZb\/msZM2WmTKszbS4QabWvGnOh92FCdfEf0Q9b77Qxu3d3n6e\/p3SR0L58+bINezfp5JUKDiCvEawwIog9Zo9983lz3v59jQZEAmLP+dUv6XlFKEwWC\/NWWCwurgoMIiYprGhhrrv\/frPu4MHu17LpktfSkjEXLtB5uG5p+lK2H9OmY+91BVfHGPnuHpG1Ts3bOuyXPhEZaVv0d75IcDLZzc2vJboR4F76ldRn0mhJyyDCpn8TMUvhbVphLbZ0A8o\/aAmpRzadAz1VSJBZ+Zq7JKU\/lqrUN8pnQV5d9FPCAeQ1ghVzwBywZphFs2i1nDWmIyYuy257+kmB7pFmQ1\/CS7PZ1+7Vq11CaluVqpN9bVvzIFXTJrPhjFkw85lmxr8xkS0srAqjHsdlRHdgqW3arVN9Qpu+zK1meGo2I7LpxSXTmT61KsiJxEhzpItMiWTSchHxCMYh+Eoah4W5LnGR1stm0+CDAyzARNMzB2cfCHyfzXZMqj0NaW5qtmsaNt0PFPpQCV1Se6Jn7FRb6mnove8SJivSrFLTrvL6n5LQDo1jld9TwsFJXnKvK4UAvL7BaqLZkIiKNC0yFZJpqRBxsTAl8mJBykLMZcYTwCxvWbVAZrdp72tpzszMEt9NW2HXXmoZIjG6WBPj8qSN0W+WIIW2RV\/3nbYQ9ExUM4LspAmUyHVuYY32UmXRDeRZ1rCIANrTpjXdMdO7e5ooETe1W2qXMS+VdVJ5uQ\/Ie1GyHi7P73FpSfxx4irDbZRkx\/f43WQmNC2zY\/Mm2hk1061ps25lm\/3goaFlsmMym5pa1bLGibAk7CkJ7ZhpV7ZMSjg4yUunRKG0BCleTSMvNheS4KC9EefeEpkK6dIaFwmxA4tdjYq0ABZcre4mvOWL3ka8JRPhiHH3zbvNtvv\/yKwcfNS057t7F\/w7OY04TZakUV1tmdaUseQ23epu9PNFQo6IzJoVichYm2KSooKkcU23zfRc27Sne4woCdi3dzaKySbxnVkyrflTlsAsNnkaV6YB9cxzPeKT+0y2O0wgXF6MX19Zui8Jjhxl6F6vDfSRMW12myka8k7LXGj3PiaICHdfsBo5jdn0bMeW4b0424TevKAa6EPk1Vdvm0uXVkyn08pMx7Zcq\/vhQkTF2tsohmSY70xJaNeJS0o4BDUvH1ApRJdvGnmRtxYRFgmPNZ6FeaZCx2\/sNcYOApJY9Ji59rz6PvZ7jhok0K7SXlin7dyjkoKQNEYrDOe7ZkN76b0v2W7LrmQ2vNDVuJjkpJccEfawL92OGPMgP8N7etxmJijr8dezuwniKdM1Hme739Ym2prOtCPeq5QOEuSs49KO6GOD\/pCzjjQhbt5825qRt21blzn5lGln6s+kJLTrxDolHEBedc4EUTd7F9qvXu0eXYC47FexmbNeirFXiLxc9WSaFe+VsBAmodyZMuSDQReZPq120jNBthfIR7r3o9bG2PNNmw3JxMUap88BJLazseUkaRGpkonTpWFJZw3puSfxoOeKmhM97WQtmlzZ7Z5ie7pvz4o1ISIoMuf59p7s\/me7S1aS5Ow3Ro\/gHngAHnY8DCkJ7dgpXqZcSjjAYaPMCJd4hp001pztkcRFG1Pyor0tMhWSYFzeYjWdZbNc+O1lyItfwkKQ\/s2ERn\/njXv6P7vlcxn6srf7Zj0iIhNcZpr0mQ2pLJkq6WIHjzr3xnoeeGsIi+\/TmTWpWbGziTLjMU6ZhkTbWmbKno0i7VqbcPXgaQ2aCMuaY4WDhfToc5nxeIzYyYLIio9CSPd1erfUylISVIUnfcEHgEUXsJRwyCUvGSaK50IKYaG4rU0xG7KThtS6rFAjDy7ex\/IRF2kx8wtWCJJbPX+ZF1mbVcjL9R52sZcClvdIpHAkj0V7pow0s94+Uh+J9TwVrQmRtR\/pgk7aGO8R8aHnQXsqSm8+Ms0RcWrzX0CzonHlM3Kxh48taXVmzO72vNWsmICYnFg70iZAPgbBBEVepuwRKF3XqZz8qHCNY0qCqsh8L1MWWIwReXH0+CtXrqyZC9u3bzdnz541TXfkaAJ5yTNdLLizr3E+RKr3WUigblk2rdm2mV7sRuEgU+G86ZnjCq7OQZOX1MpIcPKhZ77PX\/skPEmgEomxG749IDu9tOrAYdW1nrMDaTtkmpN7Z3p\/STp5FPX+Yw88fuepmdV3s9mPvCAdZMVjJvf9mLCIvOg+aVxOB5ieswSRFZkBp0zLXL3Q6iMdahId8JXakT1r19s6W\/0g6\/5NamB8KL2ocwUE9upCAhZjRF7Hjh0zR48eNU899ZQ5cuRINsq++wXl6VCKN4G82Fxo5aUMxcQmQSIuqW0I4ppb7GTCsIy5kEGui7zkIDJB6YGV5kX67YAIEkKu6J2Znss89Tu0b8RExmZFfhmTGJ0hY\/dzWR\/vW8nGZaGuei7w9G9+RjxLe4v20LbYp+zzuuzpXGvMg52ud2anPdXdD7ww2+fRlzWdeFtF0bKRT3oRULTmNcgIFhDYIC+9XlOaE7kOG5OUEqUuNn2XedfafQ8mLh0+Sex\/zS4vZKaoKsRF\/RoGeVly7kXtkOGn7NkxEWqPhDFpClSWTV4Z9tozT5xL6qokimBYg+L9KUlYmgjJ0UQ6ZPSOGFjSofiPdMi390xnqRcfUhMLucFzPbp+JlYiTxdZ9jopPQPJ4YK1KNaapPZUVJMqOodTElRF+1a0PLAYE81r0Pm8tAnS5WavgwBrjY+g1ZHuQweoR6150WFkp2fhluW1sQoFcc0tdzf6ya2eonDkucHHLNJhkZdsC5ETaVlEXByklb3ftFZB\/yaNgsq1W0vdw9vkwEdnmabbluhmzUw3xh4RPpE\/a6tMWBx1hAiPnCpU+CZu247bO8y2lW3mY5s\/Zrat29Z\/dk1oxnYPyrQzb8pOqz\/YLTta2H0\/Mj8Kk6SMQsH7UKxd1U1IMfNBauSpxLEr0q8yZUFeY0Je1I1BmQ19qVUkgbmi11MbJIH56skjsFGSF7vG9y0kJij6apdnmug+OW5QQPbzp2zEb47CUXafS753FOTF7ycSIhJjwmJHBD5zROW0Kzc\/awX\/7o5ZutojDt4bE04crZm2DUflMjnGOE+wAwyNl8szUJ6zaneumlZnd9eF\/Wr\/nhUTllUQEwlKC4G9ukqAxRiR16AcNjQJSqI6ffq02bdvnzlz5ozZv3+\/YU9GyvGya9cuwwR35513msOHDxtKjsnPxOy9jZK8tNZlBeOeXoQM7VnY8zicPt\/VtGifjC7yLhzENUry4vbL+Iks4NlDkf5NGoze+2EvPGlS41BFlujFUTfeT1yNjd+x7upyn5G14M23N1utK2tbj7hojOjQd9YOChFFEeJ7wYuZgOk5rV0NYpyGXQcENshLz7mU5kStrvK+GIlMPEREjz\/++Bpi0pmcN27caPbu3WtxZi9HJtfNmzdb8tuwYcOatT8q8nJqXWTWoiCv2rOQ7p+aMa3FBbPcOm89CwdlLmRAmkBecnCkNiaJQAYDrkuQX7552dy8fDNLfcGRJ+h9MgqFJFLep5P7VXW1b5j1piSo6sYFWIyR5lXXZNGERpmLWatiE6AkLyK4Bx980JKXJComL0lous2jIi\/SnPrCP7G5kBwGZE6u3n1LXNOLVkvgHF+kgQ3qahp5SW2MzyuxKz0RBLuMU7lBEhoR0g9+cNsmHSRnpEuX1q2Jts4E5QuzNKgxaUI9ENjQvMZW86pjgbHWxSZBegeZDs+dO2fk\/pXUzkjQSDMiaVlMgisrK94zZ0xe58+ft8KKyK\/ua2XdSl9iSWsupDxKtKGvg+0eWDSbN902i\/Ndt+rPrvus+cHtH5SKopHXr1\/84hfmru3bu25+g2SDAYLJZkXyQGQt6OLFbkZbdnrg1zG5sTnx9u3bZmVltSybG6WThPR4pHoopp9049fvGGDXGlsVzQty2HjooYcmOgEjDRCw6E5TwuG\/\/\/u\/k0jKmZkNmQyoAz4zXNVVyIRE9TBRxZgWq5IXt3t2dtbMkACv8Tr8wGFz+e7Lq2\/wneei+50pMzt71cx0Zuwz9OwXX\/2ieXTl0YG28Je\/\/KV5eGbGvPXYY6ZTc\/8H2XAipHPnuh8cTE5EOpcv323\/0N+ZiHQZ+o3+bNp021y\/vs7+n\/79oQ+9bn7605+a3\/u93zN33HHHIJubXF00L4BFd9iAxSoOhMUnP\/nJxn\/Q5JJXnst80ZUqiYudLqgOF3lps6GLvIqYDRcXFzPNq07ti8x+H777w6vQ9A4cW7dtbS5cmrFpN\/7r5n9Zc+Efrfsj60Tw3ZvfLQptsDyZhzb\/wR9Yzev2X\/91sPw4FyAsfvzjH1tT9CSne6cxBharMx1YdLEgHH7yk5+Yhx9+uPHrYyjkxd6EUuPiaaOJikyIqTps9HkYsvs7\/d\/hXUj7XByrkJ4jAisbuzBENk3d8wq1u47fsc\/TL7BxzmtVaAOLRAPzusyGg9C85PksqXFJwaRd5a9du9bnoOFylednXIeZue5hOmxw8N2sXxy30JFU0gbZbS1aN2x+joir6mHkNcK+59vdR17kX073UzmMNGAGA3mBvFxTCvMiPRKvVfNyRaWXE4fJbBwOKa\/Ruigiuk513ztkuzg9Y\/NxyczKgzrT1bcwezlMbh4\/btbdf79Z9+ijXeJapDQr3ezLk3ZBSIG8QF7+VZ\/S+qiVvPIOOhN8vr0v+i2l8FBrznVxKg9tLmxPm9nplj2ITBef6arLXGhf0iOw2z\/4QdeGff78xBIXwZHS4qz7wwJYgMj1HEtpTqwhL3JZj7lc8QljnhtmmWGZDfvOdbF3IZkLVWZeCitEB5Etp9R0pivDl3zDbUZIEX9JmgrJ37yhbvN1zpGUFmedOIDI+9HFvOjikRIOIK+KEqJP6\/LFLuy9Q+5rcaqUqhHjg83vdMztv\/gLQ2eh1m3bZtb94z8GHxnnAiktzrrHAVhA8xoLzavuhTKK+oeheZHpj2MR2uC6rsPIFIfPzGbmQiY8Mh\/S\/dquXmh32vOi6LhEXOuefrq75zWhFwQ2BLZr6mNeJKx5jaMsq5u8iISyZJNEWrTXpZNL9rLoSg2LnDvoqsVJQw5kL6\/IzbvvNmbPHrPuX\/\/VrFtZ6ZaAw0bjz7HUvSYhsEHk0LzqXmUl66+bvChdCQXRtckHeylN+lKd9IhLOmTU6hrvwYmE1M3Dh83mZ5+FwL5504ZE2rFjB7AAFtmKAZFD8ypJM\/U8Vid5sZu7TbmR46QhTYO1u8bnkBcEdnqLs55VAW0DZkP\/zEqJxHNTotS9eOquv07yyjwMWeuiBJMyBJTa56K+kqZ2ypwaSHbkItilNCGL9KtMWWAB8gJ5gbzKyI6hPlMXefV5GHIkDZWni6JnyH0ufmbOzFkSG+YFgQ2BDYGdv+KwRtKzTEDzKsEifVrXlmVj5uaNme+dqertc5G5kMM9sWMHvap2Jw1Hf7AwQV4gL5BXjKhLSVaAvGJGVJTJtK6cwLtauxpKJI2cfqQ0IQsOR+HiwAJEDiKH2bCw4Bj2A3WYDbNzXeSksTDX3ecSkTR85kJ5zmvYOEBgQ2BDYEPzipE7KckKaF4xI9or06d1kblQ5+nqmQVldHhOd1J7JA1oXlEjmdLijOpQhULAAh81evqkNCdAXgUWf6Z1cSQNFXiXSEvuaXH5WtKdFGh3ShOyQLdKFQUWENjQQmE2LCU8hvnQIM2GmdbFkTRU4F0yF2onjS1mS19YqGH2Xb4LAhsCGwIbZsMY+ZOSrIDmFTOivTNaNpoGhYCii8hLXNpJownmQm5eShMycjhKFwMWIHIQOTSv0gJkWA8OSvOK0brkntYoQkDlYQqBDYENgQ3NK0bupiQroHkFRjQLvksR2knrIs9CEUnDZS4krYvuj+JMF4QUhFSMkKIyKQmq2D6VLQcsusilhAPIKzDbQ04a0lzIREf\/H6V3oe5SShOyrPCJfQ5YQAvFBx7MhrHyYmTlqpoNs+C7HWMMucardCf67BYfRpaOGyPrvHgxBDYENgQ2NPIYWZSSrIDmlTOiVuvqLDjTnTTxMLKvKylNyJgFVqUMsACRg8iheVWRIUN5tormlTlpcOBd8i6kyPG9S5sLOcFkk8yF3FYIbAhsCGxoXjFCNyVZAc3LM6I2+G6n3TUXOgLv6szITdvnkt1KaULGLLAqZYAFiBxEDs2rigwZyrNlNa9M6yLvQgrAKyJpsBch\/Z+upkTRyAMUAhsCGwIbmleM0E1JVkDzcowo5dta6JxyOmnozMikobG7fMzkGEWZlCZk3fgACxA5iByaV91ypnL9ZTSvTOtyxC90xS6kqBtN8y7UwEFgQ2BDYEPzihGoKckKaF5qRG10jM4B516XDLDLbvREaEReTb5SmpB14wgsQOQgcmhedcuZyvWX0bzIa7DdNl33eJGrK1Wti0CEwIbAhsCG5hUjUFOSFdC8xIj2OWrQfRF816V1zZgZQ\/tjTb9SmpB1YwksQOQgcmhedcuZyvUX1bwykyF5GeZoXURYp8wpG7uQvQ4rN7bGCiCwIbAhsKF5xYiYlGQFNC8xotZkOL\/bmFOzfe7xKWtdMBv2L9mUFmeMsKlSBljgo0bPn5TmBMirN3rWZNjZs8ZRQ4eBalKerljBldKEjO1T2XLAAgIbWijMhmXlx9CeK2I2tGe7lq4aszDX3evqhYKS57rIrEjnulIxFzLQENgQ2BDYMBvGCN6UZAU0r96IWpPhnrkuafXydUmti9OdUPGm5OmKmYwwG8Js6JsnKQmq2Llethyw6CKXEg4gL2OMddRoL3STTZLWRQkneyRFLvJ0NTXdScxiTWlCxvSnShlgAS0UWijMhlVkyFCejTUb2iC8e2b64hhqrYs0sxQOJGNhwjwUu7hA5CByPVdSmhMTr3n1OWqIZJNyr4u1rtT2unhipjQhYwVv2XLAAgIbH3jQvMrKj6E9F6N52ajwSxe6jhq96PHjpHWlZseue3KAvEBeIC+QV91ypnL9IfKyThidha6jBu1z9Rw1Zs1sFq8wtQPJWJgwG8YuHBA5iBxmw9jVMuRyIfKyjhpLp7paVy+ihszXZX83e4zMmjzkLgzkdRBSEFL4qMFHTYwwSUlWTPSeV+YeT6Pai2PIWhdHjWcyixn4ppZJaULWjSGwAJGDyGE2rFvOVK4\/T\/OyjhrtA33u8XKvizwQSfNK1UlDggeBDYENgQ3NK0agpiQrJlbzytzjHVqXdeIwB+y+F2liqV8pTci6sQYWIHIQOTSvuuVM5fp9mpfVupYWujm7eoeSWevitCjSaaNyQ0ZcAQQ2BDYENjSvGDGUkqyYSM3rQGfeLG2ZN2Z2KfMwJC2LDiGTxkUEtmyWY8Y6iTIpTci6AQUWIHIQOTSvuuVM5fpdmpfVrPZ0nNE02C2eiaxyAxpSAQQ2BDYENjSvGHGUkqyYKM3Lnutaapv2gdk+cyGRFTlnLJiF5N3iIaQgpGKEFJVJSVDF9qlsOWDRRS4lHCaKvOY7S2Zhz3TfgWQ6w0X7XWQuTP08l2\/hpjQhywqf2OeABbRQfODBbBgrL0ZWTpoNTcuYLQfaxlfUaV4AAApRSURBVLSns3xdHGh3i9kytsSV2tdU3ZMF5AXyAnmBvOqWM2vqf\/nll82uXbuy+y+99JLZuXOntx2SvBYoqQk5afSC7\/LhYzqoTNc4OWhoQCCwIbAhsGFOjhHYKcmKZMyGmrh4IPIIjMlr8fx5c2Ch90Qvkgbtc50yp6xn4TgcRM6bmClNyJgFVqUMsACRg8iheVWRIYWevXXrljl8+LA5efKkOX36tNm3b585duyYOXr0qHnqqafMkSNHnPVZ8jqwx7SmF01HmQuJtOgad+KC2bB\/aoC8QF4gL5BXIQKqUvi1114ze\/futVWcPXvWbN261fC9zZs3mzNnzpgNGzaseYUlr4UDxrSXjZmbN2ae1S+TJZYk8+G4X6+++qp5+umnzdzcnGm1xr+\/eeMJLFbRARbAQq+VlOZEEmZDF1G5CE0PRLtDmhed6Zruy9U1Y2YMnemalCsUXX9ScKB+AovV0QYWwGKNzKQP\/j17zPLycuM\/dJMgL97veuSRRzIt680337Tmw5WVlUwb0wOx1GmbA1umMycNshROgplQ49DpdOyEPH\/+fOMnZN1ECixWEQYWwMInK0BeA5JEZcmr3e6YPaeWjJlbMGbJGLNqNRxQy1ANEAACQGC8EJienrYfuk2\/ktW8YsyGBD59XdIfXEAACAABIBBGgPbFU9gbT4K8yjpshIcJJYAAEAACQCBFBJIgL5erPHkY7t+\/P9dVPsUBQZuBABAAAkAgjEAS5EXdKHNIOdx9lAACQAAIAIEUEUiGvFwEFgoPleKAoM1AAAgAASAQRiAp8gp3ByWAABAAAkBgEhAAeU3CKKOPQAAIAIExQ2AsyUs6eNB4HTx40Bw\/ftysX79+zIZvtTtFI+7Tk+zFeeXKFVuRPASeMlBlsOD+upyDUsWiDA567UzynND4TYIckXJhx44djZabY0deevGx4BnniVfGmcX3TOrCqgwWkpzk8xwEOkXyKoPDuK6dMlj4nhlnOULzXM6Bpvd17MhLR+O4cePGmqC+KQojX5vLRtzXUfk53Na5c+eyyP2p4VQWC+6nxIDupUpeZXHQx09iAwE0eZ6UxYLXBwvwa9eujbUccVliQF5DntmuVCl8L1VhlAdhmQPcUkhLj83UcSqDhcSW+8\/3Up0vZXHg\/o+TF29VLHgO+NbMkMVbba+TmiZl8KDsHSCv2uB2V+wSwDG5v4bczIG9rmzEfd2AcVicVbDgZ++\/\/34Lzbe\/\/e1kNa8yOLCGcvHiRXPo0CEruOhqugALLaQyWFCdrIVy\/1955RWbxT11s7oPLyIvkpPUb0qLQn1t+tiPldnQt9k+ztE4ygYt1pOYCT7lxVkWCym4l5aWzHPPPdeX+DQkIJv2exkctMlU9qnpQiwP\/zJYcH1aE9++fbs3g0XT5kCV9jBmTR93kFeVUW7As1UWp2uRpmwyKosFf9yQiejxxx9fk7W7AcNcqAllcJDkxdnJpTdqqvOiDBYEto\/MUzUlF5lAIK8iaA2orE\/zGmezoWtxFtlol1+XqS\/MMliwkGJT0Z133jmW5BWaE3LtMFGNw7GBMnOC5kKeQ1OqRB4rZkFesUgNuBwcNrZm57c2b96cJe90wcwaB\/02DguyzOa8zyWa8Wq66cQ1rmVwcJGXFOKpftiUwWJcHZpiRS3IKxapAZfTX1pUfSjj8oCbMNTqykbcH5fzTBLsMliMI3mVwYE1T8rUoN3D6RB7qh83ZbCQz7AJdRyOksQKJpBXLFIDLjeuBy3zYAodwuSFt7KyYjec77vvvsw05qo31a9s6ktRLLZu3doHwTiYysri4NvnSVH7lINaZk5Iq4SsK2WHplhRC\/KKRaqGcggP1W8G1ORFkNNZDg4LpYcgZfJyCW6pNWgsxpW8yuIwrmtHE1jMnNDPpE7isaIW5BWLFMoBASAABIAAECiIwFi5yhfsO4oDASAABIBAogiAvBIdODQbCAABIDDJCIC8Jnn00XcgAASAQKIIgLwSHTg0GwgAASAwyQiAvCZ59NF3IAAEgECiCIC8Eh241JqdF\/iV+qIPwYbCGVXpf511V2nXsJ+laDQf\/\/jHzc6dO72vZtf5Tqdjo7XQRYf+Ke9b1YPL9P4XXnhhIoLdDntsJ+F9IK9JGOUG9DFEXtREeb6sToKps+4GQB1sgi8UlOtBPvNTR14rrpujWAQbjgJAQCAA8sJ0GAoCefnCOB7lsFJOgLxuZRFW8rQnmSqGIrPoA91VJ07owHjV+vH8eCMA8hrv8W1M7\/LIyxWSyUUwLu3NFSmBTFrf+973zLPPPmvNW7FanY6o4CJTXcalNejQQr5oDidOnLDRy6mN\/K6NGzdmZjnX+2WaEuqXfL\/E58UXX7QmuZMnT9r+u2L08eTwhTxyJXJ0jaMMhv3BD37QUHxEumJCKaWevbsxC2wCGwLymsBBH0WXQ5madebaa9eu2RBWdNFXvxTquv1MDiHTJJu+XMToi38nBbAv3p0kEJ3AkNvqMrvpfvzhH\/6huX79el\/YLvl+Xxs5bNHbb7+dEZ9rjKkNjz766JoyPpLRY7J+\/fq+PFeMu6\/P1IZQSKVxThQ7inU2Se8EeU3SaI+wryHy0vHUNHlR04nMZJqXvJxLUmhyOR0tnYmRzGFchgWyJjhJnj4SdLVRay9Uhh0emPQkKel7rH3JYMqufFt0b9u2bVnd3Fd63+HDh60G5rqXZzZ0pRfK07ykpsikFDIFu\/JtjXCa4tUJIQDySmiwUm5qVfLSmpdLW\/C9QxMRk4wkL8ZWB6Zl4esiJj0ePs2MyrnMgi6NUd\/jTAD8\/rxgylKrkqSkNShJaDHkJR1pQmbDI0eOWFhi9xVdpsmU5znaPjwEQF7Dw3qi3xQir5DZkLQjn9lMm+RY4LODgS+qviQvH\/Ew6dy4ccPs2rUrdx8nj7zoXVI7km10OS4UzQRAGtuhQ4ecbuxlyMuXGgbkNdHLuFGdB3k1ajjGtzEh8tIb96Evd+m4wFqYNMlJjSKkeUmtjs12vmfyslO79oj0iMYQFZFuDOH66tZnsMqQF9XtcqYAeY3vGk2tZyCv1EYs0fbmkZdrf0STh0vzyduXKrLn5TIj6ja59rx0n6gM50lj8ozJ7B1DaHLPy+U5qPe8Ys2Gebnbiu55SceV0McHT+NUckcluuzGutkgr7Ee3uZ0LuQJSC3NO6Scl\/051tsuxhlDI+ZyQtBlXESpy+SZNmPIK89s6up\/LHlRO31OFS5iqaJ5uTwL4W3YnDWaWktAXqmNWKLtzSOvvPNMcl9KO1PQb75zTvqcV54ZkYhBmiG5Pc8\/\/7w5evRoH6nGZNfVruMuh4eie168f5f3fp926zJnuvqrDyGXOeeV57DhIiqc80p0QTeg2SCvBgwCmjAYBEL7aoN5y+TUUneEjbrrn5yRmsyegrwmc9zHstcgr8EPq45tOMg3sGb3qU99yrDGNsj6Udd4IwDyGu\/xnajegbwGP9ysHVHNx48fNxRlY1AXmRH\/5m\/+BlHlBwXohNUD8pqwAUd3gQAQAALjgMD\/Bx6UtRuNEpO5AAAAAElFTkSuQmCC","height":260,"width":431}}
%---
%[output:50ccf71f]
%   data: {"dataType":"text","outputData":{"text":"Saved: C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\Results\\MO31456 Force_vs_Displacement_2025-06-27_10-23-38.pdf\n","truncated":false}}
%---
%[output:21cd50b5]
%   data: {"dataType":"image","outputData":{"dataUri":"data:image\/png;base64,iVBORw0KGgoAAAANSUhEUgAAAa8AAAEECAYAAACfsLssAAAAAXNSR0IArs4c6QAAIABJREFUeF7tnV2IVke29+vchG4vDjIK0zCQtOGFTnJjJoScBiWx5yJ6rkYyF05QaIWBPkjIGWHCmSGjtkoYZML0IUw+vNKAQgxMyN2JuRgNo5xciUIIGsLYRxjoQBIkhNjMTV7WNuuxurr23mt\/1N5r7ef\/hKB2165d9a9V9XtW1aqqf\/n++++\/d\/hAASgABaAAFDCkwL8AXoZaC0WFAlAACkCBTAHAC4YwVgrcvHnT7dmzx12\/fj2r99mzZ93evXtHGly5csVt37599O\/Lly+7bdu2jf791VdfZekvXLgw+tnOnTvduXPn3KZNm9ZoeffuXXfo0CF36tSp7Odbt25158+fdzMzM+s053LNzs66paUlNzk5GW2XEydOuCNHjrjjx4+7w4cPj9LQ+\/ft27fmmfB9YXnyyj1WBoHKmlUA8DLbdCh4HQVCeC0sLKyBBcOB8\/bhFYItfL8PwhAUnDYGMD9tWB7\/HX7ZQ3iF5Q5hmVeeovfV0RfPQIGuFAC8ulIa71GhQAgv3\/uIeVUMLwk4fDBxeqo0eVsPPvjgyAvzIVcGUxYthI8PL\/7dxx9\/nOvZsWfGz4Xli3mDKhoMhYACOQoAXjCNsVLAH7R\/\/OMfuw8\/\/NCFgKKff\/HFF9nUIv+OPZs8TyVvOi8GH87T9+RoKpMgl5d\/OC3ow0sy5cjlC6dBx6rxUdlBKQB4Dao5UZkyBXx4HTx4MIMFe0IMiD\/96U\/Zmhb9T4P9E088EfWa\/HcxiGLrSD6kfOjQzwkq9N4bN25ka20xeLFHSO+bnp7O1tDCfPx1Okrnl8P3zLjOlAZThmXWgt9rVgDw0tw6KFvrCvjwOnbsmDt69KjjIIlXX301C4Z4\/\/333ZtvvjmC1yOPPDIK0sjzXDjfqampdcEbvteUFyTBgIsBxfea\/vrXv64L2IgFa\/gAo7+HQSYsLADWuokhw44UALw6Ehqv0aGAD68zZ864t956y9Fa0euvv555QfR57bXX3IsvvtgavLjmRVOLefDin7OnFcuDf8YepL92Rz\/btWvXCF7hmpc\/NaqjhVAKKCBTAPCS6YRUA1EgDFR49913R54Mh6DT1Bp7Km1MG7J0kqlF3xOKBWKUra3xu\/wAjd\/85jejaU\/2HP0AkHC7wECaGtUYuAKA18AbGNVbq0AIry+\/\/HLNvq7QU6kbsMHw8GFUFV5hJGLYljQF+ec\/\/9m98MILIy+R96SVwYvyCj022AoUsKQA4GWptVDWxgqE8KIMedMyh7pv3rx53RqXD5KivWFhJKEfPl8UsRibNpTAiyD1xhtvZN4jl+u7774blT8MRuE0t2\/fHtUbEYiNzQoZ9KAA4NWD6HhlfwoU7b\/iYAoqnT9tyN5Mqk3K9L6igA1frdi0YR7kfMjG9rBRvgjY6M8W8eZmCgBezfTD08YUiG3ODYHgD\/RNjofyp+bo70XHQzWBF+Ut2ewcbnQGuIwZL4q7RgHACwYBBaAAFIAC5hQAvMw1GQoMBaAAFIACgBdsAApAASgABcwpAHiZazIUGApAASgABQAv2AAUgAJQAAqYUwDwMtdk3RU4b1OtHzIens7Q5sZX6WkS3Smy9k15ZwpSqjCSryiCsWn5U+bdtGxdPk\/tQR\/\/ctEu3493dasA4NWt3qbelnfnk3\/xYd5eojY2vlqGFzV03l1hbWjjGxLghdNCTA0sLRUW8GpJyCFmExsUi66Sb\/uCQyvwCr2soosrU9gJ4AV4pbAr7XkCXtpbqOfyhQApuswxttE2dv186Hn4xyYtLy9n5\/TR6ef04cNyDx8+7MLT0sPpIf9d\/jtiUA2n\/Ops2I2dX8jNFU658nQW3xEWnkHIz+UdPeXrEU5L5sErdvJGqH3YPrGN1GE+\/l1iVBZ\/qvjvf\/971mb04Sll31MPp5nDkz+K6v\/www+7ffv2ZXmzV7thw4bRocOsYdFm8J67E17fogKAV4tiDjGrcIC+evVqdpAtDWA8mISDFA9ueUcS+QObP\/j5+lGePBBSfv5J7+Hg6T8XXndPvwvr8N57740GQf\/ZqgArglcIlNidYHlrZn45\/IE\/tK\/YWYbhrdB05Yn\/8Qf2vPbx0+QdiSUpI+XDt1X7ZSgroz\/dWlb\/P\/zhD+53v\/tddkEn4DXEESi\/ToDXeLV35dqGlyzyIbAElyeffDI73JUuc3zllVfcyy+\/nA0i4Uns\/mDEg2HswNrwGzMPXC+99JL75ptv1t0gHKtMWF7\/m3lYLoZu3enOIniFXmAMXmFwS9HRVTGgFB0kzGWL3fHFOnCaGCzoC0LZVSp57ex7mbHzIsMvO743FmrC\/\/brz+WO2RCud6ncxc0+AHiZbbpuCs7fzldWVkYXNtLfz58\/7\/j09aLfhdNksXuk8ta2wm\/dkumgEBpURgKsf8Nx6PHUHfCawktSjpg2oYb+ZZOxYJBQxzyIhxZVdqp9nsfte9O+l+yDyS9zzJKLLt8sgnzdtuymN+EtbSoAeLWp5gDz8gdK8oA+\/PDDzNNaWlpyk5OTo\/UO8rjIK2NI8LdvBt3MzMxInbxv13lrKb6sRVOGnM6fOuSpTf+52DocPet7IJKmbDptKClH3taDPBCEV7LE6iG9YLMMXiFgijwoH2jhnWmxMvK05Kuvvrpm3ZPSAl4S6xx+GsBr+G3cuIahh+CDIFwTia13+d5AHc+LPK7XX389A2UMhnkeA4F0enp6zVRmTIyigIIi8YrgFU5f+lNpeaHysXLU8byeeOKJURBD0bpY2Z486XRqLJ+yn5V5i6x70RUwlIZmAOiLUVldGncCZKBOAcBLXZPoK1AIqFgkHwcGxL59S9e88jwv\/nkRLELVfBD474\/B0\/cKJJ5d6OEVbUjOg7kPmJhmoVdTZc0rtr7mt2HRmpevsR8MUfSlpAxUHBWa53GzfqTroUOHsi8bRVOSkmtt9PUilKhtBQCvthUdYH7+9FG47hROfRWBzZemaMDO+9ZdZT+TP1iHQCq6VDKcdiuKQCw6YSOchoyVXVKOomg7CRjzpg0pVL8oGrRs+jEWbVhl2pCAljctmRdAQtslyqYNub5tbwQfYLc2XyXAy3wTpq+AD6jYYB6LWuNSVdnnVeZ5UZ7SSxvLQBeCI4Sy5D1F8ArrkleesnL402ZUf95D5ecfyzsEEw3mtIeO9kmVrf+FA39Yxry9WFXh5YOIPfdw3VE6bRirL++lS99D8IY+FOgEXnnrIn6FQ+OLTd8UTV\/1IR7eCQVSK5AXiZn6vcgfCmhXIDm88qZG8r45+oIVBQZgekC7aaF8bSgAeLWhIvIYogLJ4RV2vthJ5XmnOMSOgClayB1iA6FO460A4DXe7Y\/a5yuQHF7hq8O1BPp9GGGUt9GU0nJobBiKvGnTJrQzFIACUAAKjIkCncHLB5K\/OB47TDUMZ+ZjiPxTEqR7UMakHVFNKAAFoMBYKdAZvMKAjKIz16gF\/D0htNGUDoON3Y8k2bQ6Vi2KykIBKAAFxkCBzuDFWoYeE5+PF56B1xa8KDyYP+S54QMFoAAUgAL5CkxMTJiQp3N4SQ4VDdPEPC\/JtCGB68CBA+7SpUtZY+zfv9\/Nz8+baJg2C\/nPf\/7Tff311+5HP\/qRe+CBB9rM2lxe0OJ+k2nRYvb5593Krl1uuce+qUWLvjsU6UA3MdBSjXaIJYVX2U28NHX43HPPJQvYIGjNzc2506dPZ2fckec1jt7XnTt33CeffGLCIFN3XmhxX2EtWmz86U\/d6p49bvW3v03d\/Ln5a9GiNwF+eDHp8Nlnn7mnn356vOHle1C8Z8s\/EiY8Y4137t++fXvNNRb+nUy8Vha7dDBseIbXrVu3MniN64cM8tq1a9lp8Nq\/TaVuI2ixFl4q7GLLFufI61pcTN38hfBSoUVvCtx7saX+kdTzIjH63KQMeNkzyNR911LnHBstAK\/UTS3O31L\/SA4vUi08gDN29FOK46EAL8Ar7LWWOqd4xKmZUI0WgFfNFmz\/MTU2IahaJ\/ASlCNJEsAL8AK88ruWmoEK8Eoy\/tXJVI1NCAoPeAlEsp7EkkGm1hpaYM0rZmOwC3tfdAGv1KOlgvzRMRUO2LCL+wrA81JgDYCXmkaggmDa0J5BpjYggFwhyAGv1GYvzt9S\/4DnJW5WuwktGWRqlaEF4IVpQwProIKBAPASiGQ9CQZshQO2AqNSYxfwvBRYg71ZGsBLjdmkK4iaQSpdFcU5QwuFIAe8xPabOqGl\/gF4pbYGBflbMsjUckELwAvThpg2TD3ONM4fARv2pgIaN3pJBoAX4AV4AV6px5nG+QNegFdoRIAX4AV4AV6N4ZI6A8AL8AK8DAxUWPNKPRSK87f05Q5rXuJmtZvQkkGmVhlawPOC52XgC41gIAC8BCJZT4IBW+GArcCo1NjFwDyvZbfsLrlLbr\/br6CVqxVBjU0Iig14CUSynsSSQabWGlooBPlA4EXQmnNzI4FvuVvujDvjjrljjv5u4WOpfwBeFiyqYRktGWTDqpY+Di0ArxTThgwu+nPaTbuL7uIIXOSBnXanS21TQwJL\/QPw0mAxictgySATS2Hqptix0cK45xWCi0B1wB1w9POj7qhbdP3dEF3VhiyNFYBX1dY1mN6SQaaWF1rA82rT8yJAbXFbsizJ4\/LBRf+2Ml3ImljqH4BX6tFSQf6WDDK1XNAC8GoLXj64GF70J\/2cPzR9uMPtSG3WreVvqX+MF7wWK7jvsbRGn2eD3HHpktzIB1T\/UaUXF93q6qpb+eILN\/3QQ8VaDLT+fqULteiy\/seOObdjh3PPPHO\/eF2+37n1dlHy\/mX3f9maVt7n2KLLoEWeGHlg2cfA+ME2MfXmm25iYkI+XvSQcrzgRXPr0s+tSHSQ0edH8DpwQFp75wZU\/1Glt2zJBin6lHbMgdY\/hFeuFl3Wf3nZuekfBnguYJfv\/wFea7QoeL\/vWeV1qC237sOL0mfel4Hxg\/sH9f\/SPiIfTZKkHC94JZFQf6aWpgJSqwkt7iusRgtDARsUfEGh7\/whr6oMZpbWvtTYhGAgALwEIllPYskgU2sNLQCvmI2V2QUBivdsVbFRDpsfTR1WebiHtGU69FCk3FcCXppaI1FZLBlkIglG2UILwKsqvOqCi95Da16WTtqw1D8Ar9SjpYL8LRlkarmgBeBVBV4ELtqzRcc90UcyTehPKVK0oRWvi8ptqX8AXqlHSwX5WzLI1HJBC8BLCi9\/83Edu6Q9XrweZiVc3lL\/ALzqWKWxZywZZGppoQXgJYFXDFwEIPbAyuyUvS3\/uCgLHpil\/gF4lVnhAH5vySBTyw0tAK8yeL0z8U42VdjWx9JGZUv9A\/Bqy0IV52PJIFPLCC0AryJ4fTD7gTs5cXKUhLwt8p7KwuH9PMN1McArTa8GvNLoqipXDNgKB2wFFqLGLhTs87qxesOdXDnpzkzfPzWjSnBGrDnp+Xk3j4N5E9k64JVIWE3ZqhmkFIgCLRSCvGd4kVdFG4\/5uKem0GKFLW1O5jJb6h+Al4IBNXURLBkktEitAODlKxwLzKB9WUXnFlZpoe\/d91WS957W0lgBePVuLukLYMkgU6sBLQAvVoAiB\/2bj+nnU6tTbmVipRUztHa6BlXaUv8AvFoxU92ZWDLI1EpCC8CLFAjPKPzl6i+zMPi2wEXvsHa6BuCVevSpkP+lS5fc3Nycu3XrlpsOT62ukI\/1pBiwFQ7YCoxKjV10uOYVHvXU1vpWrDmt3aIMeCnolKNpAcArk0LNIKXANqCFQpB3BK\/U61sx87YUJm9trMC0oYIBNXURMGArHLBTN7ogfzV20QG8mp6YIZBzXRIOledpyjp5dP2MGpsQVBzwEohkPYklg0ytNbRQCPLE8ArXtyiakNa3qmw8rmuX1vZ6WeofgFddqzT0nCWDTC0rtBgfeDW5yqQtO7S218tS\/wC82rJSxflYMsjUMkKL8YBX0xPh27JDrHm1peT6fACvdNqqyRkDtsIBW4F1qLGLlqcNw2nCPqW2Fi6vxiYEjZYLrytXrrjt27dHs9i6das7f\/68m5mZEbyivyQIlb+nvSWDTG0t0EIhyFuCl4ZpQt9+ESqftjevgddXX33l9u7d6y5cuCB+686dO925c+fcpk2bxM90lRDwArxCWwO8hgkvLdOErC6tdZHXZeUSSi63pf4xglcIruPHj7vDhw\/ncubEiRPuyJEj2e+1AgzwArwAr\/yvimoGqoaeV+yYp66+IMfeY\/FYKNPw+sc\/\/uGeffZZ99RTT7k33njDTU5OitqfoPfyyy+7V155RZ33BXgBXoDXcOGlbZqQlCZPi6YLrXlcpuHFnte2bdvcwYMHs+lDOlJpaWlJDDIR7TpMBHgBXoDXMOGlbZqQVKb9Yw+5h7LrVfjYKUQbphvw100bErB+\/\/vfu1\/96leAVzrdO81ZzfRQp7WOvwxa2F\/z0hRN6FsZeVs0hel\/CGi09mXlY6l\/jOB19+5dd+jQIXfq1CmRzlrXufzCw\/OC5wXPaziel8ZpwqLBkmBGnpelj0l4kcBF4fFhAwBedkzSkkGmVhVa2PS8NE4TltmqxcANS\/0jus+L17\/aWvO6efOm27Nnj7t+\/XrW3jHwSaIdQ7hevnzZ0Rpd3geeFzwveF72PS+t04RF8LIILqqPeXiVfaOo8vs8b84HWN7+Mj9cPy+fIoABXoAX4GUXXtamCVlp3pzMB\/8SyKx8BgOv0GPK85qKGob3gzGIfFCdPXs2i2qkTc779u1zCwsLWXTj1atXs9M9GHAbNmwYrcfxM2G+sTIAXoAX4GUTXlanCefdfHZLM3uLCNhIh+1ax0NRccqm7CiNDyo\/PYOHQPTcc8+tA5MfPELPbd68OZt2pA8fS8VgnZqayj3hA\/ACvAAvW\/Cy6m3xNCGpfcadycLlcTxUOnBRzlF4+fBgT4eLEXpJ0s3M\/HwItCeeeGIELwZc+P4nn3wyg5cPKoaXD7RQKsAL8AK87MBreXG\/m3Nzndyz1eaw6k8TUvnpwx5Ym+\/pIi\/z04b+huXwiCgGy\/Lycq0zDdnr4ilBahA+TzHPO6PAEX8akc5R5DKurKzkHhIMeAFegJcNeJ2Zd+7A4nIX43Nr7+CLJmlqkL0tq4EaLIp5eDGgfvKTn6w735B\/R5WtevqGfx4ig0oytdgUXhcvXsw2XJPnNo6fb775xl27di07+mtiYmIcJRjVGVrcb34NWqxMrLjpLXNucX7ZHVu0Y5pTq1PZHi7qT+Rtra6umvW2fNXJJj799FM3OzurfqwoXfMKpw0ZQJI1L18UH1x+njF4hdOGMXhVmTbkcuzfv9\/Nz8\/b6SEtlfTbb791n3\/+uXvsscfcAw880FKuNrOBFvfbrW8tCFyHHj\/k\/vfRFUeeV114EUgory4+9K5dK7vc\/PK8e3v6bXdm+oyjny1dW8r+tP4hm6D\/d+\/ebQdeVa9DqbJJmdfJqGFD6MXW19oO2Dh9+vTI8xpH74umAj755BNHa4fj7nlBi\/vDa19aUFDG2+5t998b\/zsrzK0trhG8ugIGTQn+z+r\/ZF7WAXfA3dl4J\/O2fn3n110VIfl7yCY+++wz9\/TTT6sfK3KvRClTSQovf39W6MXxO8IgkNu3b68J0IiFyvMzRVe3YM3rnsKW5rHL7K7p76HFWnjRdHKXU0SxEPg68KJ1JjpHkPdSNbWLsuc5KIND4K3e11VWT0v9I3fasKySkt+XnZfIMMMmZYma9dNYMsj6tZQ9CS36g1feSRlV4RU7AFfW+tVTMaToT\/K2CJgWQ+ClNbfUP5LCK7bJ2Rcxb+2L0sQ8KhwPJTXBteksGWS9Gsqfghbdw4u8I9r3RBF5sU9VeMlbu1nKcfG2fJUs9Y\/k04bNzKfZ05g2vKefJYNs1uLlT0OLbuFFwCKPpeijDV5+CDyVneBrdd9WeY+w+0UX8KraugbTY8DudsC2YiIp7aLKSRma4EXeVrhvi+7jsnozclVbTGkTVctSlj7ptGHZy1P\/Hp4XPK\/Qxix1ztT9I4UWVaDF9dMALwpz\/68b\/+V2PbLL\/fvEv2dFGxdvy\/y0YVFH4bUmaYRh6k4nzR\/wArwAr\/ze0ja8CFwc1CDto5SuT3jxFOEvV3\/pTq6czPZtWT8lo4r2lvuHyPMCvJqYQ\/\/Ptj1I9V+j+iWAFu1PodbxtvwW7AteHEnIASW0f2thYiE7EX5cP5b6B+A1BlZqySBTNwe0aBdebVxd0jW8\/IAMjoIkz+vn137udj+u\/2SJlH3EUv8AvFJagpK8LRlkasmgRTvwaupt9eV5UeAFBWXQfi0CF4GM\/r37zu7s\/M8uN2yntvU6+VvqHyJ41RFBwzNY88Kal+U5\/dR9qO5AxSeot3W6RReel+9txa4tqatF6jbqOn9LOgBeXVtHD++zZJCp5YEW9T2vNr2trjwv6bUlsAt7X3Rz4VV2tJOFyEN4XvYMEvBKrUA9eOUd7dRGaet4XgQl+hR5fzwlyAEZDLJYQAbgZW+syIWXf4VJzEABrza6bTd5oGPWG7C7aZ3+3iKxi7rh71VqVQdeRfkzpOhPWteiT9meLYkWVepkNa0lHaLwktxSbKFx4HnZ+zaV2q4sdc4+tUg1RRirU1vwikURUoAGnZDBnlqeprALe2NFIby2bdu27ibl1B2qzfwBL3sG2Wb7x\/LCIFXuhbYR\/l6lHcvg5YMnb5owNkXIRz1JygK7sDdWROHF611UnaWlJTc5OSlpf3VpAC97BpnaiDBI5cOrS2\/Lb+c8eBGQyHOiclFoe+zDaR5yD2UXXEqmCPGlJr+XWeofuWtefJ3JSy+95Pbu3Zt6TEmSP+AFeIWGZalzJukUXqa+FisTK45CyNsKf69S9jx48QG5edCidSxK45\/8Tv8umyIEvAYMr7zLIf0qI2CjSvfsNy0G7PKpsn5bqJ+3k118cOMDd+3xa+7kxMl+ClHjbEMCFIGLPC3ac9bGrcboI\/a+6BaueV24cCHXoAGv3vp65RejYwJeMaP5YPWDzGshr6vPT9maF5etSuh71fqgjwwEXlUbXmt6TBvaM8jUtoRB6t7eKD4lI7XekvzL4MVRhJQXH+lUFvouea+fBnZhb6zACRtVrdxgenRMeF6sQNtHO7XRHYoCNghSVfZr1S0P+gjgVdd2kjwHz8ueQSYxBC\/TcR2ktHlbfjuH8PL3a\/H9YLTORaHvdYIxJDY1rnYRamNJh5HnxUEaVJnXXnvNvfjiiw5rXhKz15\/GkkGmVnMctdDobcXg9fbidBaIQeHxND1I4fFtBGNIbGoc7SKmiyUdAC+JZRtPY8kgU0s9Tlpo9rZCeC3P73Bucf1VJeRxdfEZJ7so0tOSDljz6qJn9PwOSwaZWqpx0UK7t0XtzBuMT2+55M7MO3dgcTn7WdvBGBKbGhe7KNPCkg5rPK+XX37ZvfLKK27Tpk1ldRz9nqYb6zwnfkGDhFjzwpqX5Tn9OqZvwdtiaBGkaGpw\/5Zj7tL8tFtenHexE9\/r6FD1GUuDdtW6VUlvSYd104a8zrWwsJB7NFR4XYrWPV+AF+A1TvDS7m2F0OKw94tblt30\/FHnFherjLOtprU0aLda8SAzSzqsmTaUnKwRCqcVXFROwAvwGgd4afe2Qmj5ZxBmxzltmXNufh7wSkklYd5m4eXX78qVK2779u3RKm\/dutWdP3\/ezczMCCXpJxngBXgNHV407cZn+\/XTy\/Lf6kOLL4Sk1BRNuCbsfcsWwEtJ4w0CXkq0bFQMwAvwGiq8NHtbHHTBJ8LzhZDroMWNA3g1GufafBjwalPNBnkBXoDXEOGl1dvyNxdTGQlaBFk+SJfgFf0AXg1GuXYfBbza1bN2boAX4DUkeGn1tvzwdgoaoTWtLIrwh9Pfc6EFz6v22JbqQcArlbIV8wW8AK+hwKvr240lXa0xtAAvicydpgG8OpU7\/2WAF+BlHV4ava08aNU+ygnThkpGTOcALyVNAXgBXpbhpc3b4vu0+IZjnh6sDS14XkpGyvvFMA8v2u\/1wgsvuMXFxXXh8P4BvufOnat0GkfXLQV4AV4W4aXN2+IoQfrTX9NqDC3Aq+shsfR9g4DX3r173crKymg\/182bN92ePXvc9evXMwE0b07mFgK8AC9r8NLibfl7tOjvFIBRORCjdKj8IQGmDaVKJU83GHjFrkSxskGZWhnwAryswEuLt8XQok3EWR+qEvJed2gFvOoq1\/pz5uHFipw4ccIdOXJkJNDly5fdtm3bWhcsVYaAF+BlAV4ELr50MVVfKMvX36NFaXl6ULRPqyzzst8DXmUKdfb7wcCLFKN1rX379mXinT171tF0opUP4AV4aYaXBm9ranXKLUwsZKe5c3n47MHcEzHaHgAAr7YVrZ2fSXhVPZQXa1617aPzBy0ZZGpxtGjRt7dFntZ\/3vlP9\/i1x93U7JR7Z+Kd7EQMf9qQ\/t7JB\/DqRGbJS7T0D0lZc69EKXvYHLwOHCir0v3fX7wYTzs3J8sj9rz0WXpDy+8ng3Rzc27jxo31y09PSuugrP5Zpb2ykx6FWrSsf\/h++jetJeV95nLM76LQ\/GLPh8\/yqRfZYLXx2qgoBKzpi7e6tf9Ll5ybnr73fwL7j+kfq+DILjpo\/8KO2PP7Lx096mZnZ93ExIRsvOgp1fjcpHzsmFzi06fjaaUAjD0vfZbe3PL7qVOuPv+8m5qakmnQ8vuzl\/ZYf\/\/9q6ur2UbMQi0S1Z+8rSJoceMcyDG\/08LvX+HzBKRbB+6fK+iXg6YNd03sWmsXieqfa3xnzji3Y8d9eHX9fufcGrvo4f1rtOnx\/aTDxwsLgJdspEyXCmte97S1NBWQzhr606KvtS0\/CIP+zteSUDAG\/Xv3nd3u59d+3v9AhWnD1GYvzt\/SWBH1vPz1L2sRhn4rAV79Ddji3tJxwq47Zx+3G\/vHN7GX5Z+GQWHwdEpG11rkNjXg1XEvyH+dGpsQKBKF1927d92hQ4fcxx9\/bOLSybx6Al6AV2ig3h+BAAAXNElEQVQbXXXOPgIy\/OOb\/MhB+rt\/SgZr0pUWpeMQ4FUqUVcJ1NiEoMKlnldeHuYCNngxWCDK0JJYMsjU2qfWwp+aS10Xyt8\/CYMvf2RvL\/xdXyAv1QHwKpWoqwSp+0eb9QC82lRTaV6WDDK1hKm06HpdK7ae5UNr3s1nU4NF4e6ptKjchoBXZclSPaDGJgQVHJ9oQ3he\/S\/MCwwydZK2O2df0KJNxfQJD8olaPHvyrRsW4uy9+X+HvCqLV3bD6qxCUHFAC+BSNaTWDLI1Fq3pQUHQvBV96nLHQvC4Hf7a11VytGWFlXeGU0LeDWWsK0M1NiEoEKF8OLAjVOnTo2yWlhYcEtLS25yclKQfb9JELBxT39LBpnaYtrQossIwhBa0vUsiY5taCF5T2kawKtUoq4SqLEJQYVz4RVegeLnVfdk+StXrrjt27e748ePu8OHD68pXng8VSwNP88PloXxA16AV9gHmnTOLiMIw4Nyycvi\/VmS9SxB39fzpQbwkjRXJ2ma9I9OCui9JBdefKJ8CJG8n5cV3IdTmGfeuYp+uhBcEoABXoBXG\/DqMoKQocWRg\/7+rCrrWWX9UZVHDnhJmquTNObhxTCZnp5eN0XIU4nLy8vZifObNm0qFTUETwgvPrmepySvXr2aeWgcjr9hw4Zs3xlNX\/LJ9hKIAl6AVxN4dRmM4UOL79AqC3Uv7XglCdQMVIBX06Zs7Xk1NiGoUWGofBvw8q9UoZuYz58\/v2ba0F9XYzD5P6Opwc2bN2e3ONOHnp+ZmXE8rUln1OVBFPACvOrAqw9Pi0D1kfuo9anBojFAzUAFeAmG6m6SqLEJQXWTTxsSWP72t79lHtx7772X3Q3me14hqOiyyxBoTz75ZAYvH1QMLx9oYX0BL8CrCry6hhZNDT7kHsqgRd6WH5wh6LuNk6gZqACvxm3ZVgZqbEJQoU4DNtgL8+GVd44iTwuSN0YeoD+NSFOV\/NzKykruEVYMr4sXL2Z5iE9VFwhnKck333zjrl275p566in11xyk1jWmxcrESnaXFQVEpP74p7jT++jfBDFaz+JrSlKXgfPXYhcTjz7qVmlmZfHe3rU+Plq06KPu\/jtJh08\/\/dTEntBOQ+X7ghc3zv79+938\/Hzf9tH5+7\/99lv3+eefu8cee8w98MADnb9f0wt9Lb7+16\/dyUdOrrnPKmVZCVT0IVhmEFvZ5Xau7Mz+3sdHi13MPv+8W9m1yy332De1aNGHHfjvJB3o\/927d6v\/otvpJmUpvMJpw5jnVWXa8PTp0yPPaxy9L5oK+OSTTxxNv2q\/YC515yUtXv3yVXfl\/13pDFp+nejIpmfcM9l1JH1\/tNjFxp\/+NPO8Vn\/7294k0aJFbwL88GLS4bPPPnNPP\/20+rFi3U3KsSCNtgSNwQsBG22pm5+PpXnsVGqEV4Okek8s3\/Acwi7fXfQuNXaBNS8tJqFn759AkXXwunDhwprHOAJQkFdpkhi86KEwVP727dtrAjRiofJ5efmFQMDGPTXUDFKlFtJ+gvBqkPbfkJ9j3WObuiqjGrsAvLpq8tL3qLGJ0pI6t2ba0A9rjz3b9BqUPOBgk7KgpRoksWSQDaq55tEu92j5L\/b3a3UdgFFVOzV2AXhVbbpk6dXYhKCGhWteRTCrA7IibwnHQwlaq2YSSwZZs4qjx\/qEFt9Q3LQOXT2vxi4Ar66avPQ9amyitKSB51WWnsPXKV0deJXl3\/bvMW14T1FLBlnXBvqAlta1LKmGauwC8JI2WfJ0amxCUNPSTcp5eQBeAnWVJLFkkFUl63JjMZWNj2yiiEGKHLT8UWMXgJcaM1JjEwJFSgM2OA9LV6FwmeF5Ddfz6gNabZ3mLuiXnSRRM1ABXp20t+QlamxCUNgovCx4VYK6OcBrePDq4loS8q7oPakPxpXYcMo0agYqwCtlM1fKW41NCEot9rwsAg3wGg68uoAW95euzxgU9NMkSdQMVIBXkvatk6kamxAUPrrmFbtBOczLAswAL\/vw6hJatIbVxxmDgn6aJImagQrwStK+dTJVYxOCwouPhwqBBngJ1FWSxJJBsmRdQct6xGATE1NjF4BXk2Zs9Vk1NiGoVSG8\/NB4eF4CNZUmsWSQXUFrdnXW7ZzY6RZdfyeZ920uauwC8OrbFEbvV2MTAkUqnbCxdevW3OtHBO\/qPAmmDe1MG3YBLfKyCFr\/duPf3H888h\/qDx5N3WHUDFSAV+qmFuevxiYEJS4N2GjzbENBeVpNAnjphxfdafW2ezu7jDHVx58a3HhnY3a32ezsLOB1544OLQCvVKZfOV\/T8Ep5qnxlJRs+AHjphFdXJ7zzJY\/+ZmJLnbOh+Zc+rkYLwKu0rbpKoMYmBBUWB2wI8lKXBPDSBa8uTngvC8Cw1DlTdyg1WgBeqZtanL8amxCUGPASiGQ9Sd8G2QW0Yl5WrN361kKTLanRAvBSYxZqbEKgCOAlEMl6kr4MMvVhuWVeFuBVbLl92cW6UgFeaoYYNTYhUATwEohkPUnXBpkSWk0Pxu1aC822o0YLwEuNmaixCYEigJdAJOtJujLI1NBq42DcrrSwYDNqtAC81JiLGpsQKAJ4CUSyniS1QaaCVoqDcVNrYclW1GgBeKkxGzU2IVAE8BKIZD1JKoNMFYiR8mDcVFpYtBE1WgBeasxHjU0IFAG8BCJZT9K2QfI+rWPuWHZ1SBufFF4WAjYQsCG1zbb7iPS92tJZ0gHw0mY9CcrTpkG2fSIGQeuoO9rZrcRtapGgqTrNUo0W8Lw6bfeil6mxCYEigJdAJOtJ2jDINs8e7MrLgucFz0vad9voI9J3aU5nSQfAS7MltVS2JgbZZjBG114W4AV4SbtQkz4ifYeFdJZ0ALwsWFTDMtYxyLag1aeXBXgBXtKuU6ePSPO2lM6SDoCXJcuqWdYqBtlWBGHKiMGaMmSPVdGiyXssPKtGC6x5qTEXNTYhUATwEohkPYnUIOlakgPuQO0IQm1eFjwveF7SvivtI9L8rKazpAPgZdXKKpS7zCDJ26Kwd4okrPuha0coapAApvlTpoXmsrddNjVawPNqu2lr56fGJgQ1ALwEIllPkmeQbaxrEaxOu9OOTnW38LHUOVPrqUYLwCt1U4vzV2MTghIDXgKRrCcJDXIcocVtaKlzprY7NVoAXqmbWpy\/GpsQlBjwEohkPYlvkCsTK27OzTVa16IDchfdoklZLHXO1AKr0QLwSt3U4vzV2ISgxICXQCTrScggP7jxgbv2+DV3cuJkrepojR6sWhlLnbNq3aqmV6MF4FW16ZKlV2MTghoCXgKRLCdpOkU4FGhh2nC9FasZqAAvNUOMGpsQKAJ4CUSymoSiB+senlvnlmILOlnqnKn1VKMF4JW6qcX5q7EJQYkBL4FI1pJUPYeQw9vpOd6rZSHsvU67WOqcdepX5Rk1WgBeVZotaVo1NiGoJeAlEMlKkqpThAwq2pxMz9JeLQrGsBL2XqddLHXOOvWr8owaLQCvKs2WNK0amxDUEvASiKQ9SV1o8b1c1vZqNWkPS52zST0lz6rRAvCSNFcnadTYhKC2gJdAJM1JqhzpxJ4W1YfWwzSc8t61tpY6Z2pt1GgBeKVuanH+amxCUGLASyCSxiRVjnSaWp1yj9953G3duDULlR9aBGGV9rHUOavUq05aNVoAXnWaL8kzamxCUDvASyCSpiRVpgjZ03rIPZRFHY4ztLgNLXXO1HanRgvAK3VTi\/NXYxOCEgNeApE0JGkCLfK8dq3scm9OvekmJiY0VKe3MljqnKlFUqMF4JW6qcX5q7EJQYkBL4FIfSbhoArJfq08T+vXd37trl275mZnZwGvO3egxQ8GrWagArz6HGLWvFuNTQgUAbwEIvWVRLrJmKcDqZyx6UFLBplaa2hxX2E1WgBeqc1enL8amxCUGPASiNR1EukmY44W5OCNvDUtSwaZWmtoAXjFbAx2cU8VSzoAXqlHywr5S6DFU4PPuGfcR+6jUch70Unvlgyygly1kkILwAvwyu86lvoH4FVrCGz3oSrQoshBghbt75JGD1oyyHaVXZ8btAC8AC\/AK\/U40zj\/S5cuubm5OXfr1i03Pa3venpa03rbvZ2BKO\/jB2FQWj5\/kM4epOOcJB8M2AoHbEnDJU6jxi6w5pW4peXZq7EJQZHheQlEajMJRw8WQcufGvTXs+jMwTpnD1oyyDa1xjfsYjXV2AXgldrsxfmrsQlBiQEvgUhtJOF9Wuw9xfL0vayqU4NFZbRkkG1oDS1kKqqxC8BL1mAdpFJjE4K6Al4CkZokkRzjRNDi\/\/jMwbpeFrwNI95GE6Nq6Vk1AxXg1VKLNs9GjU0IqmIKXleuXHHbt28fVevy5ctu27ZtudXsa81L4mVRofnqEV7zkgZgCNp1TRJLBlm1blXTQ4v7iqnRAvCqasbJ0quxCUENzcArBBfXrQhgXcJLspbFZSZIUXr6MLAIZKnu0bJkkAKbbZQEWgBemJ3I70KW+ocJeN29e9cdOnTInTp1yp09e9bt3bvXnThxwh05csQdP37cHT58ONoaqeHFHhavT0lH1S6A5ZfFkkFKNaybDloAXoAX4FV3\/Kj83M2bN92ePXuy586fP+9mZmYc\/2xqasqdO3fObdq0aV2+bcOLvSuGFXtPZRXyowel4e1leVb5\/Y0bN9zJkyfd0aNHVW4ZqFKXpmmhxX0F1WihYNpQjRZNDbzh85Z0MOF5xUAVA1rYbk3gxWCi9SiCFYNLYhs+rPwLICXPpkjTRIcU5ekzT2hxX301WiiAlxot+uwczjlLOpiAF6937dy5c+RlffXVV9n04crKysgby4PXxYsX8z2OaZeBiWFVFVS0dMWRgnRkE61b0b81fZaXl7PN2oU6aCpwwrJAi\/viatFiem7OLe\/Y4dzRowlbvjhrLVr0JsAPL2YdtB7s4OszaHhRQ2xZ3rLeHogtVfhyL7bCjQ7C+MgR8e7\/u2+Lw\/uhgGEFbjnnzmQ3IuCjQYEdO3ZkX3S1f8zCSzJtSOIfcAdK24DOC6QPe0wjz4kAxeAqzQUJoAAUgAL2FaCj9DQepxcqawJedQM27JsRagAFoAAUgAIxBUzAKxYqTxGG+\/btKwyVR5NDASgABaDAMBUwAS+Svs4m5WE2GWoFBaAAFIACZuAVA1jZ8VBoXigABaAAFBimAqbgNcwmQK2gABSAAlCgqgKAV1XFkB4KQAEoAAV6V2CQ8PIDPEjhhYUFt7S05CYnJ3sXPFUBqp64T+XgKM7r169nxfI3gacqZxf51tGCyxULDuqizCneUUeHsO+Ms02E+o3DOOKPC7Ozs6rHzcHBK+x8PCgM2fDqBLPkPWN9sKqjhQ8O\/3k+BDoFWFLnWUeHofadOlrkPTPkcYRs0rcB7XUdHLzCo6S+\/PLLdYf6ph44usy\/7on74an8fNzWhQsXRif3d1mPNt5VVwt+t68B\/cwqvOrqEG4\/kR4E0EbbpcqjrhbcP3gAv3379qDHkdhMDOCVyipz8o1dlcI\/szoYFUlYZwO3P0j7EZvWdaqjha8t159\/ZtVe6urA9R9SFG9TLdgG8vpMx8Nbstf5nibd4EG3dwBeyeSOZxwbgCV3f3VczNZeV\/fE\/bAAQ+icTbTgZx999NFMmnfeeces51VHB\/ZQPv74Y3fw4MFs4KKP9gGsrCPV0YLyZC+U63\/16tXsFnfr0+p5ehG8aJyketO1KFRX7W0\/qGnDvMX2IZ\/GUffE\/dCIGfCWO2ddLfyB+8yZM+6tt95ac\/Fp2QCp7fd1dAinTP06aR\/EivSvowXnF3riW7duzb3BQpsNNCkPa6a93QGvJq2s4NkmnTPWSS1PGdXVgr\/c0BTRc889t+7WbgXNXKkIdXTw4cW3k\/vRqFbtoo4WJHYezK1OJVcxIMCrilotpc3zvIY8bRjrnFUW2v1vl9Y7Zh0teJDiqaINGzYMEl5lNuH3HQbVELYN1LEJsoWigCarIJcOs4CXVKmW0yFgY2a0f2tqamp0eWdMZvY46HdD6JB1FufzQqJZL+1TJ7F2raNDDF7+IG71i00dLYYa0CQdagEvqVItpwu\/aVH2ZTcut1yETrOre+L+UPYz+WLX0WKI8KqjA3uedFNDGB5Om9itfrmpo4X\/DE+hDmEriXRgArykSrWcbqgbLYtkKtuEyR1vZWUlW3B+8MEHR1NjsXytfsumulTVYmZmZo0EQ5gqq6tD3jqPRe\/Tb9Q6NuHPSvh5WQ5okg61gJdUqQTpcDzU2mnAEF4kOe3l4GOhwiawDK\/YwO17DaEWQ4VXXR2G2ndCgElsInzGOsSlQy3gJVUK6aAAFIACUAAKVFRgUKHyFeuO5FAACkABKGBUAcDLaMOh2FAACkCBcVYA8Brn1kfdoQAUgAJGFQC8jDYcig0FoAAUGGcFAK9xbn3UHQpAAShgVAHAy2jDWSt20cGvVJdwE2zZcUZN6p8y7ybl6vpZOo3mZz\/7mdu2bVvuqzl0fnl5OTuthT606Z\/ufWu6cZne\/5e\/\/GUsDrvtum3H4X2A1zi0soI6lsGLiujvL0sJmJR5K5C6tAh5R0HFHuQ9PynuteK8+RSL0oIjARTwFAC8YA6dKFB0XxifR9nVlROA193RCStF3pN\/VQydzBJu6G5qOGUbxpvmj+eHrQDgNez2VVO7InjFjmSKASbmvcVOSqAprffff9+9+eab2fSW1KsLT1SIwTRME\/MawqOF8k5zeP3117PTy6mM\/K7NmzePpuVi7\/evKaF6+e\/39fnwww+zKblTp05l9Y+d0cfGkXfkUewix1g7+odhP\/zww47OR6SP5Cgl67d3q+lgY1gQwGsMG72PKpfd1BzeXHv79u3sCCv60Ld+f1APy89wKJua5KmvGBjzzr\/zB+C88+58gIQXGHJZY9NuYT2effZZ98UXX6w5tst\/f14Z+dii7777bgS+WBtTGXbt2rUuTR5kwjaZnJxcc88V655XZypD2ZFKQ74oto9+Nk7vBLzGqbV7rGsZvMLz1EJ4UdEJZv41L0V3LvmDJqcLT0tnMNJ0GKfhATkEnA\/PPAjGyhh6L5SGAx4Yej6Uwp+x9+Ufphy7b4t+9sgjj4zy5rrS+w4dOpR5YLGfFU0bxq4XKvK8fE+RoVQ2FRy7b6tHM8WrDSkAeBlqLMtFbQqv0POKeQt57whBxJDx4cXahgfT8uAbA1PYHnmeGaWLTQvGPMbwZ3wTAL+\/6DBl36vyoRR6UD7QJPDyA2nKpg0PHz6cySJdV4xNTVq2c5S9OwUAr+60Hus3lcGrbNqQvKO8abNwSo4HfA4wyDtV34dXHngYOl9++aXbvn174TpOEbzoXb535JcxFrhQ9SYA8tgOHjwYDWOvA6+8q2EAr7HuxqoqD3ipao7hFqYMXuHCfdk3dz9wgb0wf0rO9yjKPC\/fq+Npu7xnim6njq0RhS0qARVBVwLcvLzDPVh14EV5x4IpAK\/h9lFrNQO8rLWY0fIWwSu2PhLCI+b5FK1LVVnzik0jhmWKrXmFdaI0fE8aw1Nys7cEaP6aVyxyMFzzkk4bFt3dVnXNyw9cKfvywWZs5e4oo91u0MUGvAbdvHoqVxYJSCUt2qRcdPuzNNpOEowRKhYLQgjTxEAZpima2pTAq2jaNFZ\/KbyonHlBFTGwNPG8YpGFiDbU00etlQTwstZiRstbBK+i\/Uz+ulQYTEG\/y9vnFO7zKppGJDD405BcnnfffdcdOXJkDVQlt+uGoeOxgIeqa168flf0\/jzvNjadGatvuAm5zj6vooCNGKiwz8toh1ZQbMBLQSOgCO0oULau1s5bxieX1CdspM5\/fFpqPGsKeI1nuw+y1oBX+80anm3Y5hvYs\/vFL37h2GNrM3\/kNWwFAK9ht+9Y1Q7war+52TuinJeWlhydstHWh6YR\/\/jHP+JU+bYEHbN8AK8xa3BUFwpAASgwBAX+PxzDZ7VOfH3vAAAAAElFTkSuQmCC","height":260,"width":431}}
%---
%[output:4a153fe0]
%   data: {"dataType":"text","outputData":{"text":"Saved: C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\Results\\MO31456 Work_vs_Displacement_2025-06-27_10-23-39.pdf\n","truncated":false}}
%---
%[output:50a806f9]
%   data: {"dataType":"text","outputData":{"text":"Generating compiled Force, Work, and Displacement CSV...\nCompiled data saved: C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\Results\\MO31456 Compiled_Force_Work_Disp.csv\n","truncated":false}}
%---
%[output:1c1a86d2]
%   data: {"dataType":"text","outputData":{"text":"Total Files Evaluated: 90\n","truncated":false}}
%---
%[output:5ed1d762]
%   data: {"dataType":"text","outputData":{"text":"Files Failed at 0.2\" Displacement: 0\n","truncated":false}}
%---
%[output:354a42c9]
%   data: {"dataType":"text","outputData":{"text":"Files Failed at 0.7\" Displacement: 5\n","truncated":false}}
%---
%[output:8a739eb8]
%   data: {"dataType":"text","outputData":{"text":"Files Failed for Work Values: 0\n","truncated":false}}
%---
