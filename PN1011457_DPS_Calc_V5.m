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
%%Changelog - V5.0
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
%highlighting for error-checking. Set to true to enable interactive curve highlighting
highlightEnable = false; 

% Prompt user to select the folder containing the 'data' folder
parentFolder = uigetdir(pwd, 'Select Working Directory. Note: This is the directory CONTAINING the "data" folder.');

% Check if the user canceled the folder selection
if parentFolder == 0
    disp('Folder selection canceled. Exiting script.');
    return;
end

% Create 'Results' folder
resultsFolder = fullfile(parentFolder, 'Results');
if ~exist(resultsFolder, 'dir')
    mkdir(resultsFolder);
end

% Extract MO/ER Number from folder name
tokens = regexp(parentFolder, '(MO\d{5}|ER\d{3,5})', 'match');
if ~isempty(tokens)
    mo_er_number = strtrim(tokens{1}); % Remove any leading/trailing spaces
else
    mo_er_number = 'Unknown MO/ER'; % Default if no match found
end

% Generate datestring
currentDateStr = char(datetime('now', 'Format', 'yyyy-MM-dd_HH-mm-ss'));

% Generate path list
mainsearchpath = fullfile(parentFolder, 'data');
pathlist = generatePathList(mainsearchpath);

% Display MO or ER
disp(mo_er_number); %[output:75ee82fc]

% Display pathlist
disp('Path List:'); %[output:6dfc9e74]
disp(pathlist); %[output:3115867d]
%%
% Define parameters, pass/fail metrics
fz = 2; % Set zeroing value, lbf
gate1 = 0.2; %Lower Gate
gate2 = 0.7; %upper Gate

% Define Force Gates for each displacement
val0p2USL = 370; % Upper limit returned force @ 0.2" displacement, lbf
val0p2LSL = 180; % Lower limit returned force @ 0.2" displacement, lbf
val0p7USL = 585; % Upper limit returned force @ 0.7" displacement, lbf
val0p7LSL = 295; % Lower limit returned force @ 0.7" displacement, lbf

% Define Work Value Limits at 0.7" displacement
work_Ul = 260; % Upper work limit, in-lbf
work_Ll = 126; % Lower Work Limit, in-lbf

%Error-logging
fzMaxThreshold = 0.1; % Max acceptable displacement to reach 2 lbf
startForceThreshold = 2; % Max acceptable starting force BEFORE zeroing (lbf)


%Initialize counters
totalFiles = 0;
failCount0p2 = 0;
failCount0p7 = 0;
failCountWork = 0;

% Initialize flagged curve trackers
highFzList = {};
earlyStartList = {};
%%
% Extract data from .DAT files and put into data structure
skiplines = 4; % Ignore first four lines of data
columnnames = {'force', 'disp', 'time'}; % Names of columns to be extracted
columnindexes = [1, 2, 4]; % Column index corresponding to 'columnnames'
data = getCSVdata(pathlist, skiplines, columnnames, columnindexes);

for i = 1:length(data)
    totalFiles = totalFiles + 1; % Increment total files counter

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


% Display counters
disp(['Total Files Evaluated: ', num2str(totalFiles)]); %[output:4a32295a]
disp(['Files Failed at 0.2" Displacement: ', num2str(failCount0p2)]); %[output:50041c87]
disp(['Files Failed at 0.7" Displacement: ', num2str(failCount0p7)]); %[output:21717576]
disp(['Files Failed for Work Values: ', num2str(failCountWork)]); %[output:12c21fc5]

% Generate flagged curve report
writeFlaggedCurvesCSV(highFzList, earlyStartList, resultsFolder, mo_er_number); %[output:5b6b7533]

% Write data structure to CSV
writestructure2(data, [1, 6, 8, 7, 9, 10, 11], resultsFolder, mo_er_number); %[output:372b9945]
%%
% Create Force vs. Displacement figure and reference lines
fig1 = figure; %[output:671bd52e]
hold on; %[output:671bd52e]
legendHandles = gobjects(length(data), 1); %Stores handles for legend
legendEntries = cell(length(data), 1); % Initialize an empty cell array to store legend entries
legendCounter = 0; %Initialize legendCounter
allHandles = gobjects(1, length(data));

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
    
    % Plot the curve with corresponding color
    h = plot(dispAdj, forceAdj, '-', 'Color', curveColor); %[output:671bd52e]

    % Attach dataset name to UserData for full traceability (all curves)
    h.UserData = data(i).datasetname;

    % Store handle for optional tracing or highlighting
    allHandles(i) = h;

    % Add to legend if failure detected
    if ~isempty(failLabel)
        cleanName = regexprep(data(i).datasetname, '_\d{3}\.Dat$', '');
        legendCounter = legendCounter + 1;
        legendHandles(legendCounter) = h;
        legendEntries{legendCounter} = sprintf('%s (%s)', cleanName, failLabel);
    end
end

%Trim Legend Arrays to Size
legendHandles = legendHandles(~cellfun(@isempty, legendEntries));
legendEntries = legendEntries(~cellfun(@isempty, legendEntries));


% Add reference lines
plot([gate1 gate1], [val0p2LSL val0p2USL], 'r-*'); % 0.2" limits %[output:671bd52e]
plot([gate2 gate2], [val0p7LSL val0p7USL], 'r-*'); % 0.7" limits %[output:671bd52e]

% Add figure title
title({mo_er_number, 'Force vs. Displacement'}, 'FontSize', 14, 'FontWeight', 'bold', 'Color', 'k'); %[output:671bd52e]
% Set x-axis limits from 0 to 1 inch
xlim([0 1]); %[output:671bd52e]
% Set axis labels
xlabel('Displacement (in.)', 'FontSize', 12, 'FontWeight', 'bold'); %[output:671bd52e]
ylabel('Force (lbf)', 'FontSize', 12, 'FontWeight', 'bold'); %[output:671bd52e]
grid on; %[output:671bd52e]

% Only show legend if there are failures
if ~isempty(legendEntries)
        
        if length(legendEntries) >10
            legendPos = 'northeast';
        else
            legendPos = 'northwest';
        end
        legend(legendHandles, legendEntries, ... %[output:671bd52e]
            'Location', legendPos, 'Interpreter', 'none', 'FontSize', 10);   %[output:671bd52e]
end


hold off; %[output:671bd52e]

% Final plot formatting
applyPlotStyling(fig1); %[output:671bd52e]

% Print Force vs. Displacement plot to PDF
forceFilename = fullfile(resultsFolder, [mo_er_number, ' Force_vs_Displacement_', currentDateStr, '.pdf']);
print(fig1, forceFilename, '-dpdf', '-r300', '-fillpage'); %[output:671bd52e]
disp(['Saved: ', forceFilename]); %[output:93f0d517]

% Optional highlighting prompt for Force plot
if highlightEnable
    highlightCurve(allHandles, data);
end
%%
% Create work vs. displacement graph with color-linked legend
fig2 = figure; %[output:9af6ae5d]
hold on; %[output:9af6ae5d]

legendHandles = gobjects(length(data), 1); % Preallocate for legend
legendEntries = cell(length(data), 1);     % Preallocate for legend text
allHandlesWork = gobjects(1, length(data)); % Preallocate for curve handles

for i = 1:length(data)
    dispAdj = data(i).disp;
    forceAdj = data(i).force;
    work = cumtrapz(dispAdj, forceAdj);

    % Determine color based on work failure
    if ~strcmp(data(i).workResult, 'Pass')
        curveColor = 'r'; % Red for failure
        failLabel = 'Fail Work';
    else
        curveColor = 'g'; % Green for passing work limit
        failLabel = '';
    end

    % Plot curve with corresponding color
    h = plot(dispAdj, work, '-', 'Color', curveColor); %[output:9af6ae5d]

    % Store dataset name for traceability
    h.UserData = data(i).datasetname;

    % Track handle for highlighting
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

% Reference lines and labels
plot(xlim, [work_Ul, work_Ul], 'r--');  %[output:9af6ae5d]
plot(xlim, [work_Ll, work_Ll], 'r--');  %[output:9af6ae5d]
plot([gate2, gate2], ylim, 'r-'); %[output:9af6ae5d]

text(0.02, work_Ul, 'Upper Work Limit', 'Color', 'r', 'FontSize', 12, 'FontWeight', 'bold', 'VerticalAlignment', 'bottom'); %[output:9af6ae5d]
text(0.02, work_Ll, 'Lower Work Limit', 'Color', 'r', 'FontSize', 12, 'FontWeight', 'bold', 'VerticalAlignment', 'top'); %[output:9af6ae5d]

title({mo_er_number, 'Work vs. Displacement'}, 'FontSize', 14, 'FontWeight', 'bold', 'Color', 'k'); %[output:9af6ae5d]
xlim([0 1]); %[output:9af6ae5d]
xlabel('Displacement (in.)', 'FontSize', 12, 'FontWeight', 'bold'); %[output:9af6ae5d]
ylabel('Work (in-lbf)', 'FontSize', 12, 'FontWeight', 'bold'); %[output:9af6ae5d]
grid on; %[output:9af6ae5d]

% Show legend if needed
if ~isempty(legendEntries)
    if length(legendEntries) > 10
        legendPos = 'northeast';
    else
        legendPos = 'northwest';
    end
    legend(legendHandles, legendEntries, 'Location', legendPos, 'Interpreter', 'none', 'FontSize', 10);
end

hold off; %[output:9af6ae5d]

applyPlotStyling(fig2); %[output:9af6ae5d]

% Print plot to PDF
workFilename = fullfile(resultsFolder, [mo_er_number, ' Work_vs_Displacement_', currentDateStr, '.pdf']);
print(fig2, workFilename, '-dpdf', '-r300', '-fillpage'); %[output:9af6ae5d]
disp(['Saved: ', workFilename]); %[output:0ff0e852]

% Optional highlighting prompt for Work plot
if highlightEnable
    highlightCurve(allHandlesWork, data);
end
%%
% Generate compiled Force, Work, Displacement output CSV
writeCompiledDataCSV(data, resultsFolder, mo_er_number); %[output:1ad69f23]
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
%[output:75ee82fc]
%   data: {"dataType":"text","outputData":{"text":"MO31456\n","truncated":false}}
%---
%[output:6dfc9e74]
%   data: {"dataType":"text","outputData":{"text":"Path List:\n","truncated":false}}
%---
%[output:3115867d]
%   data: {"dataType":"text","outputData":{"text":"    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_336-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_336-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_337-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_338-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_338-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_339-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_341-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_341-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_342-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_343-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_343-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_344-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_345-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_345-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_346-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_347-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_347-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_348-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_349-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_349-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_350-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_352-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_352-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_353-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_354-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_355-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_355-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_356-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_357-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_357-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_358-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_359-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_359-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_360-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_361-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_361-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_362-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_363-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_364-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_364-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_365-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_366-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_366-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_367-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_368-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_368-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_369-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_370-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_370-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_371-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_372-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_372-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_373-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_374-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_374-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_375-03_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_376-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_377-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_377-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_378-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_379-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_379-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_380-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_381-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_382-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_383-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_384-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_384-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_385-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_386-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_386-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_387-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_388-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_389-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_390-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_390-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_391-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_392-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_392-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_393-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_394-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_395-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_395-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_396-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_397-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_397-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_398-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_399-01_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_399-02_001.Dat'}\n    {'C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\data\\PN1011457_MO31456_400-01_001.Dat'}\n\n","truncated":false}}
%---
%[output:4a32295a]
%   data: {"dataType":"text","outputData":{"text":"Total Files Evaluated: 90\n","truncated":false}}
%---
%[output:50041c87]
%   data: {"dataType":"text","outputData":{"text":"Files Failed at 0.2\" Displacement: 0\n","truncated":false}}
%---
%[output:21717576]
%   data: {"dataType":"text","outputData":{"text":"Files Failed at 0.7\" Displacement: 5\n","truncated":false}}
%---
%[output:12c21fc5]
%   data: {"dataType":"text","outputData":{"text":"Files Failed for Work Values: 0\n","truncated":false}}
%---
%[output:5b6b7533]
%   data: {"dataType":"text","outputData":{"text":"Flagged curve report saved: C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\Results\\MO31456 Flagged_Curves_Review.csv\n","truncated":false}}
%---
%[output:372b9945]
%   data: {"dataType":"text","outputData":{"text":"Pass\/Fail Summary saved: C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\Results\\MO31456 Pass_Fail_Summary.csv\n","truncated":false}}
%---
%[output:671bd52e]
%   data: {"dataType":"image","outputData":{"dataUri":"data:image\/png;base64,iVBORw0KGgoAAAANSUhEUgAAAa8AAAEECAYAAACfsLssAAAAAXNSR0IArs4c6QAAIABJREFUeF7tfX+IXcd1\/yQhRjLBmEhYqkO9TyEguf\/IaRxHRcJa5Y\/ahdSkTqlaS7ArCChRmoDANA2JtLtWQvC3poKkqq38syuQ2sjgJJQGIv8RPaU2lfrDlSAUO4Tuk+rGqyAbEYIlEhJ\/OfPeuXve2Zk7c+999707732uEZbumzt35jMz53PPmTPnvOudd955x+ACAkAACAABIJAQAu8CeSU0WmgqEAACQAAIWARAXpgIE4XAa6+9Zvbu3WuuXLli+3369Gmzb9++DIOXX37Z7Nq1K\/v3Sy+9ZHbu3Jn9+80337Tlz507l9175JFHzJkzZ8yGDRv6sLx165Y5fPiwOXnypL2\/fft2c\/bsWbN169Y1mHO7duzYYY4fP27Wr1\/vHJdjx46Zo0ePmqeeesocOXIkK0Pv379\/f98z+n26Pb52T9SEQGeTRQDklezQoeFlENDkdfDgwT6yYHLguiV5aWLT75dEqImCy7oITJbV7ZHvkG3X5KXbrcnS156895XBF88AgWEhAPIaFtJ4TyMQ0OQltQ+XVsXkFUMckpi4PHWatK377rsv08IkyYXIlEHT5CPJi3+7ePGiV7NjzYyf0+1zaYONGDA0Agh4EAB5YWpMFAJSaG\/atMm8+OKLRhMU3b9+\/bo1LfJvrNn4NBWfOc9FPlyn1OTIlEkk56tfmwUlecWYHLl92gw6UYOPzo4VAiCvsRpOdCaEgCSvQ4cOWbJgTYgJ4m\/\/9m\/tnhb9IWH\/+7\/\/+06tSb6Lici1jyRJSpIO3SdSofe++uqrdq\/NRV6sEdL7Wq2W3UPT9ch9Oion2yE1M+4zlYHJMDRb8HuTEQB5NXl00LaBIyDJa2FhwczNzRl2knjmmWesM8T3vvc98+yzz2bktW3btsxJw6e5cL2bN29e47whtSafkwQTnItQpNb0wx\/+cI3DhstZQxIY\/V07mTCwILCBTzFUOCQEQF5DAhqvaQYCkryWlpbMc889Z2iv6MSJE1YLousb3\/iG+cIXvjAw8uKe55kWfeTF91nTctXB91iDlHt3dO\/RRx\/NyEvveUnTaDNGCK0AAnEIgLzicEKpMUFAOyo8\/\/zzmSbDLuhkWmNNZRBmQ4YuxrQoNSGXI0Zob43fJR00nnzyyczsyZqjdADRxwXGZKjRjTFHAOQ15gOM7vUjoMnrxo0bfee6tKZS1mGDyUOSUVHy0p6IeizJBPl3f\/d35i\/\/8i8zLZHPpIXIi+rSGhvmChBICQGQV0qjhbZWRkCTF1XIh5bZ1X3jxo1r9rgkkeSdDdOehNJ9Ps9j0WU2jCEvIqm\/\/\/u\/t9ojt+vtt9\/O2q+dUbjMtWvXsn7DA7HytEIFI0AA5DUC0PHK0SGQd\/6KnSmoddJsyNpMXYeU6X15DhsSLZfZ0EdykmRdZ9ioXjhsjG4u4s3VEAB5VcMPTyeGgOtwriYEKeirhIeSpjn6e154qCrkRXXHHHbWB51BXIlNXjS3DwGQFyYEEAACQAAIJIcAyCu5IUODgQAQAAJAAOSFOQAEgAAQAALJIQDySm7I0GAgAASAABAAeWEOAAEgAASAQHIIgLySG7LhNDh0xgieaqvj4Mqlxb\/qvFt5noxVR7bOuqu2bZjP09k3umSS0WG+H+8aDgIgr+HgnNxbQF7xQ5ZHXlSL77zVoA8Hg7wQNSR+1qZfEuSV\/hjW0gMkK4yH1RdvUB5qHkb8QJAXyCt+1qZfEuSV\/hjW0oOi5KW1Dy2sZWikTqdjY\/GxSU0fnnUd5tWaoDbHSRBkfVK7cfVJpxMpYw7NC5arYxzK0E2ybRo\/3T\/5DuorhYOK1epcWnTo8LUrdUtoDGSsxP\/5n\/\/J2shzQfZRz4\/YugmXD37wg2b\/\/v22\/9zOO++8Mws+zHMh71B4LYsGlQ4VAZDXUOFO52Wx5KWJR\/ZQCmCXaU0HwZXPSsHjC8uURzQ67T3VrYnkO9\/5TiYE5buLElgeeWkcXXETfWbHEH7cZldMQ50dmlKf+PD1mYglgcWMga8fNJactVq2wZVR2jcOeaZZ6v\/Xv\/5186Uvfckm6gR5pSNnqrQU5FUFvTF+Nm\/PSxILE4K8J5\/VUdn11zA\/LwWlJINQOo\/Y5JDyy1y3ibWAWMLWw55HXmzKW1lZMWfPnjWavGSWZi3MXZi4SD0voDDj68r15YuYT\/07fPiwJQJ67vHHH89NqaLrccWIdN0rU3do7iFS\/hgLJdU1kNfkjHWhnsaQ13333dcn5KR3lxboPgEfEjYhxxHfXpI2HRJpUPR4melYmwzL7ktVIS8K+qu1Chchu96hc3LJpJN5dfBE0LnKQh8CWnvjerRZ0KUxuu7Rcw8++GAW3d41QfPqzotTWXYsCy0SFB4pAiCvkcLf3JfHaCG+vSVposvLAByTEDFEXnl7X9J0yPsksrzP5Ona78kbqapmw5iI7z6Sl\/dd5JUXCZ\/Iatu2bc4I+rK\/sWPgamPoXoi88uYPyKu58mMYLQN5DQPlBN9RlLx8Dhp5wodgidW8qCyZ3bZu3RqNJveBtK1Wq2XNYHnu6XkOBWXJS0eL9zlscP2aULVJzke+riSa0iTp2xdzmS11X2Pmgm8sY8krNL6uDwSQV\/RSGMuCIK+xHNbqnYoVWEX3vLSm5Nrzko4VciOeny3iEi4JSWpUPq0vT4vyoep7Rmosvj0nl+bjahu\/o8iel6tuqYnlZYn27TvmjUGIqNisLMvJ\/bSYuuX8iUlvU30loIamIgDyaurIjLhdseTlM3lR80N7H1Qm7\/ki3mg+uKSw1sQZMqnRflRMnq08TzhqV+iQst574764sjC7+ukT+lKrcj1XxCOxiLeh1MJjCK1I3bHkxf0d9EHwES9LvF4gAPLCdHAiEEte\/LAW4CEzonypa+9JCx0t4GLd2UNamq5Xe0NWJS+Ng689msD0vpvUhAg7Puclhbmrbv1xQLjSOTs6J+V7lup3nZEKjUEMUfnMi7F1h8jL1V\/OhI2lPl4IDIW8tHBybYjrSefaiNcTHF9V4zUZ0Rs\/AmXMmcATCIwzArWTl8+jy2dKkWBLAvOZFkBg4zw90Tet2eZ5VwItIDBJCNROXjrSQV6IHia0V155xezatcsZ+iXv3MckDRz6OlkIQPOarPFGb8MI1E5evOh8GpLLs8p3wJS6w+7S0g2aCHLDhg3h3qIEEAACQAAIjAUCtZIXk9DFixfNoUOHrNcVXdJk6DroqgmNDzLK6AhFHQrGYrTQCSAABIAAELAI1EpeeW7QecFEqWHSc4kOmEozImlZOmZckcOrGHsgAASAABBIG4GhkRdvNOugrb7wNIMiL3IL5os0N1xAAAgAASDgR2DdunVJwFMrecWYBF3x2LTZ0KV5xZgNibgOHDhg2u22HYzZ2VkzMzOTxMAMspG\/+tWvzFtvvWXe\/\/73mzvuuGOQVSdXF7BYHbKmYHH35cvm5gMPjHQuNQWLkYJgjCEcKAMDbdU0ncSGTl7aJCjDw7An4aAcNoi09uzZYxYXF21sO9K8JlH7unnzpvnxj3+cxISse\/ECi1WER4oFWURaLduYu\/\/kT8zN737XGLpHf6an654Ga+ofKRZD763\/hYTDT37yE\/Pwww9PNnkRRDoB4LVr17IUCOyB6CvDDhoyFxMTnCvZoB4SJq\/l5WVLXpN60YS8fPmy2bFjR+MnZN1jBCz6yWtk84JIamHBmMVFY\/bs6f7\/wIHu\/0ewVjEvuvMiJRxq1bwIjJh0D74yVQ8pg7zSm5Agr7oRaAh5UTOYwMisT4Q1IuJKTWjXOUNAXgpdHWXDFZeujvBQIC+Ql17oKS3OOoXUSAU2kRVpXXT19qP7TIW7dxszP1939\/vqx7xIT1bUrnkNdQaql4G80puQdc8XCKmGaV5kKmSP4OXluoffWz\/mRXqyAuQ1suUyvBdjYTZIYA9v2INvGum8IMLiPS7a82InDTIdjuAaKRYj6K\/vlSnhAPJq0MSpqykpTci6MOB6gUVDiJz3uWiva8sWY+gIy+xst3EJO2wsmSUza3r9qHsy11B\/SusD5FXDBGhalSlNyLqxAxYNIS850ExeQ97nkk0YxLwg4jpgDphFs5gsgQ0Ch7rXMNcP8hJI\/\/rXvx4W7kN9z+3bt62r\/AMPPDDxrvLAYnXqNQYLNhvOzQ11XciXDQKLLWaLmTbTlrxSvQaBQ5G+v\/e97y1SvK8syKsHBxHXCy+8YCh1Oi4gAASAABCoHwFKf\/WpT33KlCExkFdvfN5++23z+uuvm69+9avmjTfeqH\/U8AYgAASAwAQj8OEPf9h8+tOfNlu2bAF56XlQxFWeyYvCVYG8JnhFoetAAAgMBQGycp04cQLk5UJ7ksjrYx\/7mNUa3\/e+9zkn3o9+9CPzxS9+0f72Z3\/2Z+Zzn\/ucDdIr78vf6O80sZ5\/\/vm++j7\/+c+bJ554wlBgZAp0LC\/dBlcZLr+0tGQojc0\/\/MM\/mG9+85tr2hz6Pa+tPiy4PU8\/\/bSN3ea6fvnLX5qvfOUr5tKlS8EFLOuhgKYaL+4DVeSq19UOPR7cCMad\/52Hbd4Y8fM8B\/Q401fwM888Y+69996+\/v\/sZz8zTz75pKFQa3oO0b\/z2uMDUr\/LhaF8lvHU75LzmcrrtuYNZGgMNV43btzow8FXN48Bj6ecC65nfOtAl5Vzm5\/hPoT6XWR90ntD64TWLQU6p7lC\/fzOd75jZRDJFVoL\/\/7v\/27n0l133eVcUyCvnJkJ8uoHhxeSXOxaqPqEGtUkJ78WICHCkC2Rgti1aEO\/awLUQk8LMy3wQ4uyDHnROyTxaDwkzj6C4HbqMdHElUdgeWPkIgKNnW8cpWD04esjXtcS9WHgIzD5Tjn3fG0JCXKfcHa9X7Y1pl4uL4X2qMmryPrk8QqtkxB50Ycv1+GaGyAvkJdFwPVFpoU8L7yPfvSjmealv5p95BX68tdff5\/4xCeshqYFsV7EmrxCv3OfZHu0wInRPOS0kcKpiADWi1sKVY2XxIH7mEe6si6tcXDdIZLzaUN52PH4+zQMiVXRL3+JuZ5n\/JXOX\/FsJaBnNNHJful5x3ObnnNZDrgNer388z\/\/c6Zx+qwUsVqda\/75tMY8rTD2txjNK3Z95r3TtU6kheTf\/u3f+jQvIi8eZ5rr+qMQ5AXyCpKXFnZTU1N95CWFqIu8pJDmvGBSgLgmtRZyUjjQ++gPmThZAMryrt\/lMOuvSE0CMSZHWV\/M4ndNM36OSIRMJXKB8m+MFxONxN6ldeZpvpq4pRYQGiOX0KZ7Gru8L2X5kUR\/j9VQY4SwixR9GkCeiTJPWMp2uD4A+B7jyh9g9ByPY4zmxfNPkmAR8tIfcPKdZcyGMevTZbrX4+ZaJ3SPslX4zIR54wryAnkFyYsXg9a8WHgRibh+4y9XmqAf+tCHrK3\/M5\/5jN0v8pGXi4xoET\/33HP2y\/anP\/1p9nf6ytblfb+7yIaSjfLeDLfVZ47yaVQxZOGbYnIxEwlQW+Qi3rhxo7ly5YohbYDJ66GHHnJqpPyOPC1QE7zULEJjpInAhR2VcZm3XGY60syoz5xqqIjGqvGUmqDPHE3P\/OIXv7AY+8hLtj20h6SJivbyNKHRWD322GOWpHncQuTls4DEkpfPvMh9rkpevvUpNV3XfK+yTlxkTu8AeYG81pCXDxKeuHIi\/vCHPzQf\/\/jHreZAv1+\/ft1qZXS5zC4ssKUACS1YLdjyvsbovXm\/S7PW97\/\/\/SwzNrc1z3HFJWBd\/YnRFKiMJK\/\/+7\/\/syQlN66pDOWso2zhTF7kzUrknycEfYtd981HGL4+hbDL24vj8fbtv1FfyxKY1Bp9Zmaamx\/5yEesk4+LvPJMi67xdGkReVqbi+yKCPm8PS9NTFKr1e285557MsesWLNt0fWZh1cZxxyfZQPkVRN5\/fa398XKsJGUe\/e7r\/W9N09o+\/ZWmKBIKJBAJcHxT\/\/0T+ZP\/\/RPG0leLKBIoyGyoksTrUsASfOeNHXl7RPGDKpclEykpJGQ7f+Tn\/ykFbL\/+Z\/\/2adpVSEvblPoK9hFXjHYMR7sLUZ7Fiy0eQ5t2rTJ9ocuLTyLeGq68PXt7bHAjNFeYse0bvLSezwx5CUx8XlQjoK8YjH1rRkf8YO8aiKvW7f+yty61XUtb+K1fv3TZv36\/5c1rcgE08Lv6tWr2decz5zEL4rVvGLNXy7zjk\/z0hvhISHObXYJZfot9mvaN\/5SAH7rW9+yZlW62LxFfaNLOq5UMRtyO0IOJq4xKoudHgvWzKVwjh2H0DqSZjv2ZOMPFSLSGPKid+hymjiIDKkfWgP2OcIUmSu+OmLanqf5sqY+KPIKzSE5VlXXCcgrNPMdv1dxlSfN6ze\/+d0Sbx3OI+95z\/8aqX1VIS\/5hc2t97ks533VS0+xPNNfWbNhyN2YzFZ0aaHkI68YgZI3mvrrfW5uzpq16NKaSlmHDflhEbtf4RqjGOwowoz2EI0hLx++RbDTe07nzp0zf\/zHf2zN2a6L8NSu2rxvE0NeWiOmc315QjpWgPtMjzFzzXVEZBBmw6oOGzFtzxtrkFcJTqhCXiVeN9JHqpKX\/uorQl7Ucb3I2GXZ5SJbJ3mRUOID2HlmrVAbYgZT95mdWehZ7bHmcpWnclLzlKYifp7K8KFhNp\/Jci7NtSx58SFTcuDh\/SttNnS5tPvMsjECTc4z6Vj04osvWiLNIy8yAX\/2s5+1HwwuzSRvD861Xnx7jUU0L58WGkMAej7Jsa+ieRVdn3LcBrlO9H4ZzIY5KwTk5QbHt8CkUCxKXkUOQYYWROh37lVIUOjeS0FfRlvQ9fkImwSudnAY1iFlKahiXMqpvPZadEUfkUTgc9oo4rDhM5HlRdlwEcAwDikXIS\/f3I0hrzxnmKrkFbM+87YE5D5ozIedLANvw6KIGWNAXsXIi0rzRCtKXvRsbPiZEDmFfg+Rl+wHl9UayiD2aWJMOnn7KNLLjtsZculnTSSPmGI8KPP6r9vlapMmjSLE5RJsdK9seCg970Lu7PL9sq957481G8q5V+acl2wP9YP3Upk8XGZknzefXv2h9emaN1XXCc55lSAuemSSyKskRHgMCACBASNQNMLLgF\/fqOqYMKlRiLBRYGhAXgXAQtEMgTzzDReq6hY+rnADu9Vzir6AtOM69q5+8XxAbMOCow7yKggYilsEIIDLTwRg18WOcQhF+iiPdBpP0jbEBz7wAUSVLzpcIK+iiKE8EAACQGA4CMDbMAdnkNdwJiHeAgSAABAoigDIC+RVdM6gPBAAAkBg5AiAvEBeFoG82Ib0OzIpr2b7dbmo8zQq4ogRcrOWUS2QSXntQo09GM9PxpyViikjWxIaQy4bynOme6cdFUIRTmL3xspElee2hVzldR9C6ySUjBKZlCt8H0yS2TBEXpLA5BkdZFLun2BlyUt\/IOjxGNYhZfnevLNgvvN8vnnU1EzKcvTkvI6Jfu4SzsikvIpoVfJCJmWQVxQCeeGhZNgdCh6LTMr9kBYJUur7aqf7yKT8MxucmOIUhq5BZVLm9xRNiaLXCzIpXwoNWV+qIrbksGwhzRGZlIMQxheYVM1LmyB0lAdkUu6fQ7ERCnxmFWRSjl+TvpJ5kRi0BuDSqmLKyHe7Ip\/oKBrIpBxeJ4Q7MilXn\/9ragB5dSHxaV70G5lJkEnZn3wzb1pK0kMm5R+ZUDZeH5bybFiZTMoyikMo2zK3wRXuSRMaMimvjliVMFGIbViC3CaVvHxQIZPyWgEbEwfQh6ckL2RSHl0mZWm6ysu27DL5uvbyXJkQYmMbFg0WLc3NrlBKMfEzQ5YDZFIuQR6jfqQKeSGTcn+0cR7LvMjTpMFJk6XviysUeNf3e0w2YGRSXk1PI7WYGOxSzKSs4wjGehu6BL4vFxfN\/aLkhUzKq9If+bxKMGEV8kIm5WrkhUzK91oipwuZlOMWb9FMypqQfdmWkUn5Y1mm9NiEpq79wSLR+mOexzmvnHVRhbyQSflXfXme8jSvoplay2peobMyyKTcHaWyyShTy6Qck21ZJqzkOUwaKTIpb8mSnIbOmMVqs6E9TU1+IK+ayCvuW7E5pZBJubvngkzK5ckrtUzKseR16dJaN3BkUv6ozTju2t+TUi30oRkjAX37yiAvkJdFoCp5UR3IpByzFFfLIJNyP15FElIOKpOyHrEiWkLsIeUie17IpLx2DcHbsJhcsaWrmA1LvG6kjwyCvKgDyKQcP4wxnmDIpJyPpzQFl82kLN9QhLykiZX+jkzKT5uHH36477B9FRd5whSZlOPlSV\/JSSKvkhDhMSAABAaMADIprwKKTMolJxfIqyRwE\/4YEiqWnwDADpmU5exBJuWSawnkVRK4CX8MArj8BAB2XeyQSbmLAzIpl1xLIK+SwOExIAAEgEDNCMDbMAdgkFfNsw\/VAwEgAARKIgDyAnlZBEL5vJCMEsko5VLxeZH5XNj1AVN5rILqjcmfpZfqoJJR+kyVocO31J5QMkq9rkIekdxHJKM8YZCMsiSr02OTpHmFyIvwYAJDMsquS7DrQjLK1VBCEp8mJ6P0JU0MkVfonJcmaMYjRGBMynfddZehCB90SDoUHSbUVn532UzKPvmQ99GBZJQVyKfqo5NKXnohIBll\/kxCMsoThuIC0hVKd+86txOKau5Cf5DJKGVUeUpNH3PFJKPU\/aJ6n3nmGXPvvffmapouV\/mi589i+sBlYvDXZThXWZGPNdc6QTLKIiNVoCzIqwsWklHmT5qYxe+qgZ9DMsoCi9JTtGwyyrxzRHmtCiWjPH78uDl8+LAlKmlyj0mh44ooUYS8tJYmtd4ymlfR2KM+3FzrpJHJKF9++WWza9cuZz+2b99uzp49a7Zu3Vp91tZYA8irCy6SUfpzTVWJIIBklL8yrVbLzrEioaH0kq+SjNJl2guZ9eQHnSSGvGgo9EyMhh7KnRXaG\/SZF\/m5quRVJqq81Mjp7ydOrGrqMeJ7KOGh3nzzTbNv3z5DAS9jr0ceecScOXPGbNiwIfjIrVu37NfMyZMnzenTp+27+NLvfuqpp8yRI0f66tSE+tJLL5mdO3d63zup5OUDBMkokYySgrHeuHHDfP\/73zczMzN2qrAw8jlrUBkWnnnnuMoSmNxb0WasUKJJX3tCBFY0nxdhwM\/k1Y1klGulj8+yMTBvwxjykM06duyYOXr0qL0VS2CSfCR5+UhTEphPE8wjsCrkhWSU1fJ5SY1PC7VQpGoko1yyVg0fGYS0RZdpa1yTUeq+yrkT44wQm0lZEmweSfsSWuY5bLjaqTVKbuc999yzJjdXyOwd0gZDHx1F4qa6PpxrT0ZJBPLlL3\/ZfO1rX4vSoqTGFPOcJihJXqS57d+\/3xw8eNCQrfmVV16xJksmxTvvvHONxsbk6dLQuG1VyAvJKKuRF5JRIhll0BSjChRNRumrXwvLubm5vi0OIovr169bj9MYs6EkrpDZz2d6jNnzytN8B01eMSZQxjc2i3TseCwvL9uiA9O82KRHlRKBrF+\/vujcyy0vNTUqyOTlMiXKe6RZbdy40ezdu9fWz3ttNIno3ubNm71myyrkhWSUSEYZWgD6i1cKSTYtbdq0qS+T8tTUlM2jdMcdd9hMy9o7TmtVV69eLZwFd1KSURJ2ZPrUThUx5BWbjFKaJUMaCs2XkOaVR37yXTw3YjIXhDSvqg4bMcSbt1aGonnRHhTtIR06dMjuR9Fm7CCIjInm\/vvvt3389re\/7SQvNgFqQnvwwQfXEBXXKQlNA1iFvEKCq2m\/F1HtXWan2AOjPm8rX24rV7K7smbD0FkZJKPszsqy5JVaMko6Q\/X4449bDYr3yn7+859HubPHJKOUpruQxsXyILTnVcSUSXWya34VzUvOCa7nox8do2SUbNYjwqJJ8elPf3og5MVEdPHiRev19txzz\/U5bEhzoty\/Yk2NNDRqkzQjknMIP7eysuL1fAR5uSnWt8CQjLLYJ4mPsEmr0g4O0hEhzzxELdBOCz6nBJ8gjHHn9s0B38FUqXX42hOjmTDCg0pG6Tt8G3N+KXRIueg+FfUNySjXrqHavQ2lthOzhGOdNHg\/i0iIvpK0t+EwyOv8+fOWAMnE6Lt++9vfmtdff9228Y033oiBoFFlqmpe3Bkko4wf1hiTDpJR5uM5iGSUmsBiiItbJQlMehGGItbkaVBVznnJ9pCW9K1vfcs8+eST1sxMXqEuM3LIbMh91X3SfXB99IScg0KrZWjJKPPOdulGxpAXExM9SyTmcrxwkZc2G7o0ryJmQ2777Oxs5h6s+0OTg\/bWUiWv0CTC70AACAwHASSjXMV56MkopQmxyp5XiAzJu\/DrX\/+6+dKXvtRnShy0w8bi4mKmefm0r7ffftuaa0Bew1ngTX4LclKVHx1gh2SUcvaMLBklazdXrlzJ2hOjcXHhGPIicqSNYukqf+3atT4HDZfGxubIulzlyy9fPJk6AhDA5UcQ2HWxQzLKLg4jSUYZIp5QdAvX9PdF2GjiIeXyyxdPAgEgAASAQAiBgZ3zki\/KC+OkDxQXOQ+G8FCh4cTvQAAIAIHJQKAW8mJNiM586fiCTECdTic6puGohmKSXOVHhTHeCwSAABAog0At5MUE9YEPfMBLXtTYKs4cZTpb9JlJIq+Qay8yKSOTslw\/Tc+kHDoLJ928dVmd9TlPbvhc5fkZZFL2J23VEU74kDu79Y8skzLveeno73x4uMyeV1HyqVoe5NWPIDIpv2bouITvIC6hVfaMED0rPxDyzh6FBHOVQ8ryvTFnkXSEdN9H0LAzKbPgo9BProv75sMyhsBCh5SRSTk\/43iIvCjBKWPsOsA+MM2raDqUIl6HVUmo7POTSl7IpPx5G08wNqRPkSClci5q4Sffp73uJCH5DoL7whHp2HK+g8\/6nb7+y3KavJqYSZkxd2mLvkSr9Exe3ilkUv5EX8zNS5cuBcVsYzMpg7zeHtsIG8iknL8uYyMU6Fr4OWRSDsq9YIHc0oBCAAAgAElEQVQi8S7lV7wraKwvHJFsBDIpb8niJroCRLsGzLVO6N6OHTvsh4LLTDi0CBvBGZZYAWhe3QFDJmVkUualywKIHK7YJCc1FFc8P6nBSc2MtLa6MynrdmtzYNlQTK5I58ik7BfwVcJE1R7bMDFeimrupJKXDxxkUkYm5dQyKdNcDiUn1SlRYgITu7QIXzoTTaDIpDwbJX9DHx4D2\/Mq1JpEClchL2RSrpaMUmp8yKT8ROYIwik88hwKQmav0FewS3inmEmZxYxPI\/LtVdZBXnJ\/E5mUv1mIAYaWz+vcuXNRDRt3hw1kUq5GXsikjEzKUYJEFAplIc77CMrbB9OmUGRS\/mafNhtKZdP4TMpw2Oh32EAmZWRSDglfZFL+iiEvNfbc4\/M95CIdulxmOxd5hVL9xDhsuMgLmZTjHTYan0k5NNlS\/L2K2TC1\/oYWuewPMilf8u6jFBl3LYA\/85nP2Ky+dLFZ8BOfWOuSLIWp9PSSrvL8PNXF2XTZcUKWc3mKjUMmZcphtby8bEL7UJrwCK+vfvWrWf4rH5Eik\/KYZVL+8pe\/bL72ta8ZylQce5HGVua52PqrlAN5udFDJmVTSlvQaCKTcj8iIfOTLB2bSTlksqrzkDIyKQ9mndTubajNhpRryxf+SWddbur+F8irGHlJJwufR1XeZngoUyu3psiZnrwzKHmOC1rw6HpCTg8xH03IpPw5q+HQVYS4JLahTMoxZ\/DqCA8VCrcWE70kdB7NNceQSTlm5XXLvOudd955h4sX3fei55pKXNS2SSKv+CFHSSAABOpEAJmUV9EdeiZlenVePq\/t27ebs2fPmq1bt9Y5ByrXDfKqDOFEVoCEiuWHHdghk7KcPSPLpFx+CjfjSZBXM8YhtVZAAJcfMWDXxQ6ZlLs4jCSTcvnp25wnQV7NGQu0BAgAASAgEUCEjZz5APLCYgECQAAINBMBkBfIyyIQ8o5CMkoko5RLpQnJKF17IzqXWYwnYUwZn5gIJaPk50KpYnT9eq8nz+2eno2N7O46nxbjkemSEaGUQaG8d6F8XiNLRtlMri7WqknSvELkRcghGSWSUfIK8uUUG1YySrmSJflI8oo5wxVTJoa4uIzriIh8R0ySSy5\/1113ma98pRuFZNTk5RvXPAKrSl5DS0ZZjBbSKD2p5IVklEhGSSu0yckopQSRQlKSV0yiyZgyLmkVk4ySntPZlGPIy+UqXzXEUp7EjdG8dBlX5JeQVG9sMspQw1P8HeTVHTUko8yfvTGL31UDklF2tYoqlyYHV8ZpScI6WkNMbENX+0LJKCk8FQt4ev6tt94y73\/\/+7OwXxS6yneVzTGmtWL+tyTMMmZDF+mEAgXkzXfZnsYmo5SHlvls13\/8x3\/Yfu3bt6\/KnB3KsyCvLsxIRolklLzgmpaMUpIPnRt1kVdMxPii0SxiklE+9NBD5rHHHrOmP\/r7E088ESQvX4zRWM3LZ15kAq9KXmyVycv64BLOVSLS1B4eSjdYH1Jm8iI75tGjR83p06cbT2CTSl6+LwMko0QyyiYlo5TmNR3l\/ec\/\/3kWkFgSkwxPtrCwECwzO+tOnFg0GWUoxiKvOZ+Qj4mT6IpGEROCLGQ5CBFqTGivmBxpPrnja18t3oYcu\/DixYs2kgZdX\/jCF8w3vvENc99995nDhw8bSiN+5syZQkF8h6JuiZdUIS8ko6yWz0tqfEhGiWSUeu1rQc2aDWteqZMXOX6ws4ZcCy4Z6Nqb9O213XPPPTZq\/vve977MQ7Fu8iqSsSLPRKv3C2shLzYX7ty50xw5csRu\/DJ5kWp\/7NgxGz5qnMkLySirkReSUSIZZd7HKgtc\/rDRe1A+8pLmN5\/mpU10VZNRUj9iNa9QQs087z6f5yS9nwX\/oMiriNkwtu++8a49k7J8cZ7mReX27t1rduzY4Y06P2wNy\/e+qprXb37zu03pypp2vOc9\/2ve\/e5r2f0iX0cu04YO61MkqnzRDeHQZrHv95C7MQlCuiinlmuTWydLjN2HiDWHzM3NZfE+Gb9NmzbZvRLWKKampgyZ7qgtrrM9emyuXr265ks7JHjK5vN6\/fXX+9pKzhh6LK5fv27bLzWLosko84Q0Y03YfOQjH7F4VnXYqJKMktsTK8B9+cdi5ppcgzw3BmE2LLo+9XyPaXueoBwqeVFD8gLz0u8vvfSSIc2syVcV8mpyv1xtq0peWqAUIS9qjy+3lTafUNk6yYv2TjQ5SK9ANuWE2hAz\/khG2d1DdOGbh18seVEdkvjp3zrRZJ3JKGUfipIXPXvixAnDyTBjCEDPJ6qDE5FW0byKrk\/Z70GuE6111mI25Ma7UqQ0OQWKXjAgL7cIQTLKwSTZQzLK\/vkVs\/HvIzWXuS3mAHJMmZDmLH\/3fbTFklfIapBnNswLalyVvGIOKbs09qJatQvroXsbxnx5Nr0MyKsYeVFpX+QFrgnJKFcxjTHp+PZA5NewHCUfAegN\/JjICHll8lyfdWQFV5t0e6oQF\/Xfh1NM6KeYMjEE5iMu2b6YQ8pVznkhGWU8q\/Qlo9SPkUPGv\/zLv2R7W7QYaL+L1OGmmwypL5NEXvFDjpJAAAjUiQCSUa6iO5JklERc+\/fv78uULPfBcM6rzumPukeJAHJSlUcf2CEZpZw9Q09GyXtd1AjtDs\/a17h7G5ZfvngydQQggMuPILDrYodklF0chp6Mksmr1WqtcYdnN\/pxP6RcfvniSSAABIAAEAghUIu3IRPUyZMn17jEs+nw4MGDY3nOi9ys33jjjRDu+B0IAAEgAAQqIPA7v\/M71n+CHG7e+973Fq7J67Axaee8fv3rX5sXXnjB0NcALiAABIAAEKgfgVdeecX8+Z\/\/eakX5XobTtI5L0KPCIz+DOs6ZU6Zpd5\/bdO2f3NeV1vGzC4a07pqzKI70KihMu3p7h9jTMtMGTN9wXSWdndtz609pt1qmaXpljGdlmm1jDG726ZjOvndPTVrzNJM993T7W7ZGUc7F+aNaXffZWZPdctOBeoeFtANfE\/LdP+jcR\/IReNkB75jx7XvorlB11THvnPaTJsZM2Nu3rxpLq1cMp1Wx1xcd7FvLnD75sycuWqu2nb2zU+qc37emM6Us\/nT08bMzQ2kZ0OphLCgrZBt27aZdevWDeWdTXzJsHEgjauM1kXY5ZJXE8Et0qYirvJF6h1EWSKNLWaLmTWzhgQE\/X3N1Wl1iYOIYXbJmMUDuWWIkOjPzIwxHEy70zHm8uWb5tHP3m9WHj1olqbmzalTxtB9KkvtmJ0xZmae\/tb9b8Es9L+H23GhR44kIInApi+sEho9MT9nLIku9QSpr82DALBhdbCw3212W4K4YC74P0aG1XYaDyI1Gr\/eRWM+PdMxnavGtKd6HyHTF+xcoHZb\/msZM2WmTKszbS4QabWvGnOh92FCdfEf0Q9b77Qxu3d3n6e\/p3SR0L58+bINezfp5JUKDiCvEawwIog9Zo9983lz3v59jQZEAmLP+dUv6XlFKEwWC\/NWWCwurgoMIiYprGhhrrv\/frPu4MHu17LpktfSkjEXLtB5uG5p+lK2H9OmY+91BVfHGPnuHpG1Ts3bOuyXPhEZaVv0d75IcDLZzc2vJboR4F76ldRn0mhJyyDCpn8TMUvhbVphLbZ0A8o\/aAmpRzadAz1VSJBZ+Zq7JKU\/lqrUN8pnQV5d9FPCAeQ1ghVzwBywZphFs2i1nDWmIyYuy257+kmB7pFmQ1\/CS7PZ1+7Vq11CaluVqpN9bVvzIFXTJrPhjFkw85lmxr8xkS0srAqjHsdlRHdgqW3arVN9Qpu+zK1meGo2I7LpxSXTmT61KsiJxEhzpItMiWTSchHxCMYh+Eoah4W5LnGR1stm0+CDAyzARNMzB2cfCHyfzXZMqj0NaW5qtmsaNt0PFPpQCV1Se6Jn7FRb6mnove8SJivSrFLTrvL6n5LQDo1jld9TwsFJXnKvK4UAvL7BaqLZkIiKNC0yFZJpqRBxsTAl8mJBykLMZcYTwCxvWbVAZrdp72tpzszMEt9NW2HXXmoZIjG6WBPj8qSN0W+WIIW2RV\/3nbYQ9ExUM4LspAmUyHVuYY32UmXRDeRZ1rCIANrTpjXdMdO7e5ooETe1W2qXMS+VdVJ5uQ\/Ie1GyHi7P73FpSfxx4irDbZRkx\/f43WQmNC2zY\/Mm2hk1061ps25lm\/3goaFlsmMym5pa1bLGibAk7CkJ7ZhpV7ZMSjg4yUunRKG0BCleTSMvNheS4KC9EefeEpkK6dIaFwmxA4tdjYq0ABZcre4mvOWL3ka8JRPhiHH3zbvNtvv\/yKwcfNS057t7F\/w7OY04TZakUV1tmdaUseQ23epu9PNFQo6IzJoVichYm2KSooKkcU23zfRc27Sne4woCdi3dzaKySbxnVkyrflTlsAsNnkaV6YB9cxzPeKT+0y2O0wgXF6MX19Zui8Jjhxl6F6vDfSRMW12myka8k7LXGj3PiaICHdfsBo5jdn0bMeW4b0424TevKAa6EPk1Vdvm0uXVkyn08pMx7Zcq\/vhQkTF2tsohmSY70xJaNeJS0o4BDUvH1ApRJdvGnmRtxYRFgmPNZ6FeaZCx2\/sNcYOApJY9Ji59rz6PvZ7jhok0K7SXlin7dyjkoKQNEYrDOe7ZkN76b0v2W7LrmQ2vNDVuJjkpJccEfawL92OGPMgP8N7etxmJijr8dezuwniKdM1Hme739Ym2prOtCPeq5QOEuSs49KO6GOD\/pCzjjQhbt5825qRt21blzn5lGln6s+kJLTrxDolHEBedc4EUTd7F9qvXu0eXYC47FexmbNeirFXiLxc9WSaFe+VsBAmodyZMuSDQReZPq120jNBthfIR7r3o9bG2PNNmw3JxMUap88BJLazseUkaRGpkonTpWFJZw3puSfxoOeKmhM97WQtmlzZ7Z5ie7pvz4o1ISIoMuf59p7s\/me7S1aS5Ow3Ro\/gHngAHnY8DCkJ7dgpXqZcSjjAYaPMCJd4hp001pztkcRFG1Pyor0tMhWSYFzeYjWdZbNc+O1lyItfwkKQ\/s2ERn\/njXv6P7vlcxn6srf7Zj0iIhNcZpr0mQ2pLJkq6WIHjzr3xnoeeGsIi+\/TmTWpWbGziTLjMU6ZhkTbWmbKno0i7VqbcPXgaQ2aCMuaY4WDhfToc5nxeIzYyYLIio9CSPd1erfUylISVIUnfcEHgEUXsJRwyCUvGSaK50IKYaG4rU0xG7KThtS6rFAjDy7ex\/IRF2kx8wtWCJJbPX+ZF1mbVcjL9R52sZcClvdIpHAkj0V7pow0s94+Uh+J9TwVrQmRtR\/pgk7aGO8R8aHnQXsqSm8+Ms0RcWrzX0CzonHlM3Kxh48taXVmzO72vNWsmICYnFg70iZAPgbBBEVepuwRKF3XqZz8qHCNY0qCqsh8L1MWWIwReXH0+CtXrqyZC9u3bzdnz541TXfkaAJ5yTNdLLizr3E+RKr3WUigblk2rdm2mV7sRuEgU+G86ZnjCq7OQZOX1MpIcPKhZ77PX\/skPEmgEomxG749IDu9tOrAYdW1nrMDaTtkmpN7Z3p\/STp5FPX+Yw88fuepmdV3s9mPvCAdZMVjJvf9mLCIvOg+aVxOB5ieswSRFZkBp0zLXL3Q6iMdahId8JXakT1r19s6W\/0g6\/5NamB8KL2ocwUE9upCAhZjRF7Hjh0zR48eNU899ZQ5cuRINsq++wXl6VCKN4G82Fxo5aUMxcQmQSIuqW0I4ppb7GTCsIy5kEGui7zkIDJB6YGV5kX67YAIEkKu6J2Znss89Tu0b8RExmZFfhmTGJ0hY\/dzWR\/vW8nGZaGuei7w9G9+RjxLe4v20LbYp+zzuuzpXGvMg52ud2anPdXdD7ww2+fRlzWdeFtF0bKRT3oRULTmNcgIFhDYIC+9XlOaE7kOG5OUEqUuNn2XedfafQ8mLh0+Sex\/zS4vZKaoKsRF\/RoGeVly7kXtkOGn7NkxEWqPhDFpClSWTV4Z9tozT5xL6qokimBYg+L9KUlYmgjJ0UQ6ZPSOGFjSofiPdMi390xnqRcfUhMLucFzPbp+JlYiTxdZ9jopPQPJ4YK1KNaapPZUVJMqOodTElRF+1a0PLAYE81r0Pm8tAnS5WavgwBrjY+g1ZHuQweoR6150WFkp2fhluW1sQoFcc0tdzf6ya2eonDkucHHLNJhkZdsC5ETaVlEXByklb3ftFZB\/yaNgsq1W0vdw9vkwEdnmabbluhmzUw3xh4RPpE\/a6tMWBx1hAiPnCpU+CZu247bO8y2lW3mY5s\/Zrat29Z\/dk1oxnYPyrQzb8pOqz\/YLTta2H0\/Mj8Kk6SMQsH7UKxd1U1IMfNBauSpxLEr0q8yZUFeY0Je1I1BmQ19qVUkgbmi11MbJIH56skjsFGSF7vG9y0kJij6apdnmug+OW5QQPbzp2zEb47CUXafS753FOTF7ycSIhJjwmJHBD5zROW0Kzc\/awX\/7o5ZutojDt4bE04crZm2DUflMjnGOE+wAwyNl8szUJ6zaneumlZnd9eF\/Wr\/nhUTllUQEwlKC4G9ukqAxRiR16AcNjQJSqI6ffq02bdvnzlz5ozZv3+\/YU9GyvGya9cuwwR35513msOHDxtKjsnPxOy9jZK8tNZlBeOeXoQM7VnY8zicPt\/VtGifjC7yLhzENUry4vbL+Iks4NlDkf5NGoze+2EvPGlS41BFlujFUTfeT1yNjd+x7upyn5G14M23N1utK2tbj7hojOjQd9YOChFFEeJ7wYuZgOk5rV0NYpyGXQcENshLz7mU5kStrvK+GIlMPEREjz\/++Bpi0pmcN27caPbu3WtxZi9HJtfNmzdb8tuwYcOatT8q8nJqXWTWoiCv2rOQ7p+aMa3FBbPcOm89CwdlLmRAmkBecnCkNiaJQAYDrkuQX7552dy8fDNLfcGRJ+h9MgqFJFLep5P7VXW1b5j1piSo6sYFWIyR5lXXZNGERpmLWatiE6AkLyK4Bx980JKXJComL0lous2jIi\/SnPrCP7G5kBwGZE6u3n1LXNOLVkvgHF+kgQ3qahp5SW2MzyuxKz0RBLuMU7lBEhoR0g9+cNsmHSRnpEuX1q2Jts4E5QuzNKgxaUI9ENjQvMZW86pjgbHWxSZBegeZDs+dO2fk\/pXUzkjQSDMiaVlMgisrK94zZ0xe58+ft8KKyK\/ua2XdSl9iSWsupDxKtKGvg+0eWDSbN902i\/Ndt+rPrvus+cHtH5SKopHXr1\/84hfmru3bu25+g2SDAYLJZkXyQGQt6OLFbkZbdnrg1zG5sTnx9u3bZmVltSybG6WThPR4pHoopp9049fvGGDXGlsVzQty2HjooYcmOgEjDRCw6E5TwuG\/\/\/u\/k0jKmZkNmQyoAz4zXNVVyIRE9TBRxZgWq5IXt3t2dtbMkACv8Tr8wGFz+e7Lq2\/wneei+50pMzt71cx0Zuwz9OwXX\/2ieXTl0YG28Je\/\/KV5eGbGvPXYY6ZTc\/8H2XAipHPnuh8cTE5EOpcv323\/0N+ZiHQZ+o3+bNp021y\/vs7+n\/79oQ+9bn7605+a3\/u93zN33HHHIJubXF00L4BFd9iAxSoOhMUnP\/nJxn\/Q5JJXnst80ZUqiYudLqgOF3lps6GLvIqYDRcXFzPNq07ti8x+H777w6vQ9A4cW7dtbS5cmrFpN\/7r5n9Zc+Efrfsj60Tw3ZvfLQptsDyZhzb\/wR9Yzev2X\/91sPw4FyAsfvzjH1tT9CSne6cxBharMx1YdLEgHH7yk5+Yhx9+uPHrYyjkxd6EUuPiaaOJikyIqTps9HkYsvs7\/d\/hXUj7XByrkJ4jAisbuzBENk3d8wq1u47fsc\/TL7BxzmtVaAOLRAPzusyGg9C85PksqXFJwaRd5a9du9bnoOFylednXIeZue5hOmxw8N2sXxy30JFU0gbZbS1aN2x+joir6mHkNcK+59vdR17kX073UzmMNGAGA3mBvFxTCvMiPRKvVfNyRaWXE4fJbBwOKa\/Ruigiuk513ztkuzg9Y\/NxyczKgzrT1bcwezlMbh4\/btbdf79Z9+ijXeJapDQr3ezLk3ZBSIG8QF7+VZ\/S+qiVvPIOOhN8vr0v+i2l8FBrznVxKg9tLmxPm9nplj2ITBef6arLXGhf0iOw2z\/4QdeGff78xBIXwZHS4qz7wwJYgMj1HEtpTqwhL3JZj7lc8QljnhtmmWGZDfvOdbF3IZkLVWZeCitEB5Etp9R0pivDl3zDbUZIEX9JmgrJ37yhbvN1zpGUFmedOIDI+9HFvOjikRIOIK+KEqJP6\/LFLuy9Q+5rcaqUqhHjg83vdMztv\/gLQ2eh1m3bZtb94z8GHxnnAiktzrrHAVhA8xoLzavuhTKK+oeheZHpj2MR2uC6rsPIFIfPzGbmQiY8Mh\/S\/dquXmh32vOi6LhEXOuefrq75zWhFwQ2BLZr6mNeJKx5jaMsq5u8iISyZJNEWrTXpZNL9rLoSg2LnDvoqsVJQw5kL6\/IzbvvNmbPHrPuX\/\/VrFtZ6ZaAw0bjz7HUvSYhsEHk0LzqXmUl66+bvChdCQXRtckHeylN+lKd9IhLOmTU6hrvwYmE1M3Dh83mZ5+FwL5504ZE2rFjB7AAFtmKAZFD8ypJM\/U8Vid5sZu7TbmR46QhTYO1u8bnkBcEdnqLs55VAW0DZkP\/zEqJxHNTotS9eOquv07yyjwMWeuiBJMyBJTa56K+kqZ2ypwaSHbkItilNCGL9KtMWWAB8gJ5gbzKyI6hPlMXefV5GHIkDZWni6JnyH0ufmbOzFkSG+YFgQ2BDYGdv+KwRtKzTEDzKsEifVrXlmVj5uaNme+dqertc5G5kMM9sWMHvap2Jw1Hf7AwQV4gL5BXjKhLSVaAvGJGVJTJtK6cwLtauxpKJI2cfqQ0IQsOR+HiwAJEDiKH2bCw4Bj2A3WYDbNzXeSksTDX3ecSkTR85kJ5zmvYOEBgQ2BDYEPzipE7KckKaF4xI9or06d1kblQ5+nqmQVldHhOd1J7JA1oXlEjmdLijOpQhULAAh81evqkNCdAXgUWf6Z1cSQNFXiXSEvuaXH5WtKdFGh3ShOyQLdKFQUWENjQQmE2LCU8hvnQIM2GmdbFkTRU4F0yF2onjS1mS19YqGH2Xb4LAhsCGwIbZsMY+ZOSrIDmFTOivTNaNpoGhYCii8hLXNpJownmQm5eShMycjhKFwMWIHIQOTSv0gJkWA8OSvOK0brkntYoQkDlYQqBDYENgQ3NK0bupiQroHkFRjQLvksR2knrIs9CEUnDZS4krYvuj+JMF4QUhFSMkKIyKQmq2D6VLQcsusilhAPIKzDbQ04a0lzIREf\/H6V3oe5SShOyrPCJfQ5YQAvFBx7MhrHyYmTlqpoNs+C7HWMMucardCf67BYfRpaOGyPrvHgxBDYENgQ2NPIYWZSSrIDmlTOiVuvqLDjTnTTxMLKvKylNyJgFVqUMsACRg8iheVWRIUN5tormlTlpcOBd8i6kyPG9S5sLOcFkk8yF3FYIbAhsCGxoXjFCNyVZAc3LM6I2+G6n3TUXOgLv6szITdvnkt1KaULGLLAqZYAFiBxEDs2rigwZyrNlNa9M6yLvQgrAKyJpsBch\/Z+upkTRyAMUAhsCGwIbmleM0E1JVkDzcowo5dta6JxyOmnozMikobG7fMzkGEWZlCZk3fgACxA5iByaV91ypnL9ZTSvTOtyxC90xS6kqBtN8y7UwEFgQ2BDYEPzihGoKckKaF5qRG10jM4B516XDLDLbvREaEReTb5SmpB14wgsQOQgcmhedcuZyvWX0bzIa7DdNl33eJGrK1Wti0CEwIbAhsCG5hUjUFOSFdC8xIj2OWrQfRF816V1zZgZQ\/tjTb9SmpB1YwksQOQgcmhedcuZyvUX1bwykyF5GeZoXURYp8wpG7uQvQ4rN7bGCiCwIbAhsKF5xYiYlGQFNC8xotZkOL\/bmFOzfe7xKWtdMBv2L9mUFmeMsKlSBljgo0bPn5TmBMirN3rWZNjZs8ZRQ4eBalKerljBldKEjO1T2XLAAgIbWijMhmXlx9CeK2I2tGe7lq4aszDX3evqhYKS57rIrEjnulIxFzLQENgQ2BDYMBvGCN6UZAU0r96IWpPhnrkuafXydUmti9OdUPGm5OmKmYwwG8Js6JsnKQmq2Llethyw6CKXEg4gL2OMddRoL3STTZLWRQkneyRFLvJ0NTXdScxiTWlCxvSnShlgAS0UWijMhlVkyFCejTUb2iC8e2b64hhqrYs0sxQOJGNhwjwUu7hA5CByPVdSmhMTr3n1OWqIZJNyr4u1rtT2unhipjQhYwVv2XLAAgIbH3jQvMrKj6E9F6N52ajwSxe6jhq96PHjpHWlZseue3KAvEBeIC+QV91ypnL9IfKyThidha6jBu1z9Rw1Zs1sFq8wtQPJWJgwG8YuHBA5iBxmw9jVMuRyIfKyjhpLp7paVy+ihszXZX83e4zMmjzkLgzkdRBSEFL4qMFHTYwwSUlWTPSeV+YeT6Pai2PIWhdHjWcyixn4ppZJaULWjSGwAJGDyGE2rFvOVK4\/T\/OyjhrtA33u8XKvizwQSfNK1UlDggeBDYENgQ3NK0agpiQrJlbzytzjHVqXdeIwB+y+F2liqV8pTci6sQYWIHIQOTSvuuVM5fp9mpfVupYWujm7eoeSWevitCjSaaNyQ0ZcAQQ2BDYENjSvGDGUkqyYSM3rQGfeLG2ZN2Z2KfMwJC2LDiGTxkUEtmyWY8Y6iTIpTci6AQUWIHIQOTSvuuVM5fpdmpfVrPZ0nNE02C2eiaxyAxpSAQQ2BDYENjSvGHGUkqyYKM3Lnutaapv2gdk+cyGRFTlnLJiF5N3iIaQgpGKEFJVJSVDF9qlsOWDRRS4lHCaKvOY7S2Zhz3TfgWQ6w0X7XWQuTP08l2\/hpjQhywqf2OeABbRQfODBbBgrL0ZWTpoNTcuYLQfaxlfUaV4AAApRSURBVLSns3xdHGh3i9kytsSV2tdU3ZMF5AXyAnmBvOqWM2vqf\/nll82uXbuy+y+99JLZuXOntx2SvBYoqQk5afSC7\/LhYzqoTNc4OWhoQCCwIbAhsGFOjhHYKcmKZMyGmrh4IPIIjMlr8fx5c2Ch90Qvkgbtc50yp6xn4TgcRM6bmClNyJgFVqUMsACRg8iheVWRIYWevXXrljl8+LA5efKkOX36tNm3b585duyYOXr0qHnqqafMkSNHnPVZ8jqwx7SmF01HmQuJtOgad+KC2bB\/aoC8QF4gL5BXIQKqUvi1114ze\/futVWcPXvWbN261fC9zZs3mzNnzpgNGzaseYUlr4UDxrSXjZmbN2ae1S+TJZYk8+G4X6+++qp5+umnzdzcnGm1xr+\/eeMJLFbRARbAQq+VlOZEEmZDF1G5CE0PRLtDmhed6Zruy9U1Y2YMnemalCsUXX9ScKB+AovV0QYWwGKNzKQP\/j17zPLycuM\/dJMgL97veuSRRzIt680337Tmw5WVlUwb0wOx1GmbA1umMycNshROgplQ49DpdOyEPH\/+fOMnZN1ECixWEQYWwMInK0BeA5JEZcmr3e6YPaeWjJlbMGbJGLNqNRxQy1ANEAACQGC8EJienrYfuk2\/ktW8YsyGBD59XdIfXEAACAABIBBGgPbFU9gbT4K8yjpshIcJJYAAEAACQCBFBJIgL5erPHkY7t+\/P9dVPsUBQZuBABAAAkAgjEAS5EXdKHNIOdx9lAACQAAIAIEUEUiGvFwEFgoPleKAoM1AAAgAASAQRiAp8gp3ByWAABAAAkBgEhAAeU3CKKOPQAAIAIExQ2AsyUs6eNB4HTx40Bw\/ftysX79+zIZvtTtFI+7Tk+zFeeXKFVuRPASeMlBlsOD+upyDUsWiDA567UzynND4TYIckXJhx44djZabY0deevGx4BnniVfGmcX3TOrCqgwWkpzk8xwEOkXyKoPDuK6dMlj4nhlnOULzXM6Bpvd17MhLR+O4cePGmqC+KQojX5vLRtzXUfk53Na5c+eyyP2p4VQWC+6nxIDupUpeZXHQx09iAwE0eZ6UxYLXBwvwa9eujbUccVliQF5DntmuVCl8L1VhlAdhmQPcUkhLj83UcSqDhcSW+8\/3Up0vZXHg\/o+TF29VLHgO+NbMkMVbba+TmiZl8KDsHSCv2uB2V+wSwDG5v4bczIG9rmzEfd2AcVicVbDgZ++\/\/34Lzbe\/\/e1kNa8yOLCGcvHiRXPo0CEruOhqugALLaQyWFCdrIVy\/1955RWbxT11s7oPLyIvkpPUb0qLQn1t+tiPldnQt9k+ztE4ygYt1pOYCT7lxVkWCym4l5aWzHPPPdeX+DQkIJv2exkctMlU9qnpQiwP\/zJYcH1aE9++fbs3g0XT5kCV9jBmTR93kFeVUW7As1UWp2uRpmwyKosFf9yQiejxxx9fk7W7AcNcqAllcJDkxdnJpTdqqvOiDBYEto\/MUzUlF5lAIK8iaA2orE\/zGmezoWtxFtlol1+XqS\/MMliwkGJT0Z133jmW5BWaE3LtMFGNw7GBMnOC5kKeQ1OqRB4rZkFesUgNuBwcNrZm57c2b96cJe90wcwaB\/02DguyzOa8zyWa8Wq66cQ1rmVwcJGXFOKpftiUwWJcHZpiRS3IKxapAZfTX1pUfSjj8oCbMNTqykbcH5fzTBLsMliMI3mVwYE1T8rUoN3D6RB7qh83ZbCQz7AJdRyOksQKJpBXLFIDLjeuBy3zYAodwuSFt7KyYjec77vvvsw05qo31a9s6ktRLLZu3doHwTiYysri4NvnSVH7lINaZk5Iq4SsK2WHplhRC\/KKRaqGcggP1W8G1ORFkNNZDg4LpYcgZfJyCW6pNWgsxpW8yuIwrmtHE1jMnNDPpE7isaIW5BWLFMoBASAABIAAECiIwFi5yhfsO4oDASAABIBAogiAvBIdODQbCAABIDDJCIC8Jnn00XcgAASAQKIIgLwSHTg0GwgAASAwyQiAvCZ59NF3IAAEgECiCIC8Eh241JqdF\/iV+qIPwYbCGVXpf511V2nXsJ+laDQf\/\/jHzc6dO72vZtf5Tqdjo7XQRYf+Ke9b1YPL9P4XXnhhIoLdDntsJ+F9IK9JGOUG9DFEXtREeb6sToKps+4GQB1sgi8UlOtBPvNTR14rrpujWAQbjgJAQCAA8sJ0GAoCefnCOB7lsFJOgLxuZRFW8rQnmSqGIrPoA91VJ07owHjV+vH8eCMA8hrv8W1M7\/LIyxWSyUUwLu3NFSmBTFrf+973zLPPPmvNW7FanY6o4CJTXcalNejQQr5oDidOnLDRy6mN\/K6NGzdmZjnX+2WaEuqXfL\/E58UXX7QmuZMnT9r+u2L08eTwhTxyJXJ0jaMMhv3BD37QUHxEumJCKaWevbsxC2wCGwLymsBBH0WXQ5madebaa9eu2RBWdNFXvxTquv1MDiHTJJu+XMToi38nBbAv3p0kEJ3AkNvqMrvpfvzhH\/6huX79el\/YLvl+Xxs5bNHbb7+dEZ9rjKkNjz766JoyPpLRY7J+\/fq+PFeMu6\/P1IZQSKVxThQ7inU2Se8EeU3SaI+wryHy0vHUNHlR04nMZJqXvJxLUmhyOR0tnYmRzGFchgWyJjhJnj4SdLVRay9Uhh0emPQkKel7rH3JYMqufFt0b9u2bVnd3Fd63+HDh60G5rqXZzZ0pRfK07ykpsikFDIFu\/JtjXCa4tUJIQDySmiwUm5qVfLSmpdLW\/C9QxMRk4wkL8ZWB6Zl4esiJj0ePs2MyrnMgi6NUd\/jTAD8\/rxgylKrkqSkNShJaDHkJR1pQmbDI0eOWFhi9xVdpsmU5znaPjwEQF7Dw3qi3xQir5DZkLQjn9lMm+RY4LODgS+qviQvH\/Ew6dy4ccPs2rUrdx8nj7zoXVI7km10OS4UzQRAGtuhQ4ecbuxlyMuXGgbkNdHLuFGdB3k1ajjGtzEh8tIb96Evd+m4wFqYNMlJjSKkeUmtjs12vmfyslO79oj0iMYQFZFuDOH66tZnsMqQF9XtcqYAeY3vGk2tZyCv1EYs0fbmkZdrf0STh0vzyduXKrLn5TIj6ja59rx0n6gM50lj8ozJ7B1DaHLPy+U5qPe8Ys2Gebnbiu55SceV0McHT+NUckcluuzGutkgr7Ee3uZ0LuQJSC3NO6Scl\/051tsuxhlDI+ZyQtBlXESpy+SZNmPIK89s6up\/LHlRO31OFS5iqaJ5uTwL4W3YnDWaWktAXqmNWKLtzSOvvPNMcl9KO1PQb75zTvqcV54ZkYhBmiG5Pc8\/\/7w5evRoH6nGZNfVruMuh4eie168f5f3fp926zJnuvqrDyGXOeeV57DhIiqc80p0QTeg2SCvBgwCmjAYBEL7aoN5y+TUUneEjbrrn5yRmsyegrwmc9zHstcgr8EPq45tOMg3sGb3qU99yrDGNsj6Udd4IwDyGu\/xnajegbwGP9ysHVHNx48fNxRlY1AXmRH\/5m\/+BlHlBwXohNUD8pqwAUd3gQAQAALjgMD\/Bx6UtRuNEpO5AAAAAElFTkSuQmCC","height":260,"width":431}}
%---
%[output:93f0d517]
%   data: {"dataType":"text","outputData":{"text":"Saved: C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\Results\\MO31456 Force_vs_Displacement_2025-06-26_18-35-21.pdf\n","truncated":false}}
%---
%[output:9af6ae5d]
%   data: {"dataType":"image","outputData":{"dataUri":"data:image\/png;base64,iVBORw0KGgoAAAANSUhEUgAAAa8AAAEECAYAAACfsLssAAAAAXNSR0IArs4c6QAAIABJREFUeF7tfQ+MV9WV\/2lrcWCzW1LoOk0TGcwvHbXJQo3VcZko02YFN92U0GRRIRmobaYlrjppjTYWGCCknZXtVLeKpFEgga5jUmM2dgWSLZBCqmlChqy1wNoykjT5ssFmSgxM7K7+ct6X8537vXPve\/f9ue\/d877nGQN8v\/fde+7nnns\/33Puued+5MMPP\/wQ5BEEBAFBQBAQBBgh8BEhL0ajJaIKAoKAICAIRAgIeYkidBQCZ86cgTVr1sCpU6eifu\/fvx\/Wrl3bwuDEiRPQ39\/f+vfx48dh2bJlrX+\/++67UflDhw61PluxYgUcOHAAFixY0IbllStXYHh4GHbv3h19vmTJEhgfH4fe3t5ZmJNcfX19MDY2BnPnzjWOy\/bt22Hz5s2wbds22LRpU6sMtr9u3bq2d\/T2dHlscneUQkhn2SIg5MV26ETwLAjo5DU0NNRGFkQOVLdKXjqx6e2rRKgTBZU1EZhaVpdHbUOVXScvXW6dLG3yxLWXBV95RxAoCwEhr7KQlnaCQEAnL9X6MFlVRF4uxKESE5XHTqO1df3117esMJXkksiUQNPJRyUv+u7111+3WnZkmdF7unwmazCIARMhBAELAkJeohodhYC6aF933XVw+PBh0AkKP79w4ULkWqTvyLKxWSo2d56JfKhO1ZJDVyaSnK1+3S2okpeLy5Hk092gHTX40tlaISDkVavhlM4kIaCS18aNGyOyIEuICOKHP\/xhtKeF\/+Nif8sttxitJrUtIiLTPpJKUirp4OdIKtju6dOno702E3mRRYjt9fT0RHtoej3qPh2WU+VQLTPqM5YRl2GStsj3ISMg5BXy6IhshSOgktfWrVthy5YtQEESO3fujIIhXnnlFdi1a1eLvG688cZWkIbNcqF6u7u7ZwVvqFaTLUiCCM5EKKrV9Itf\/GJWwIYpWEMlMPy7HmRCwAqBFa5iUmFJCAh5lQS0NBMGAip57d27F5577jnAvaJnnnkmsoLwefrpp+Ghhx4qjLyo53GuRRt50edkaZnqoM\/IglT37vCzlStXtshL3\/NSXaNhjJBIIQi4ISDk5YaTlKoJAnqgwksvvdSyZCgEHV1rZKkU4TYk6Fxci6olZArESNpbo7bUAI3vfOc7LbcnWY5qAIh+XKAmQy3dqDkCQl41H2DpXjsCOnldvHix7VyXbqlkDdgg8lDJKC156ZGI+liiC\/LHP\/4xPPjggy0rkc6kJZEX1qVbbKIrggAnBIS8OI2WyJobAZ28sEI6tEyh7gsXLpy1x6USSdzZMD2SUA2fj4tYNLkNXcgLSerZZ5+NrEeS6\/Llyy359WAUKnP+\/PlWvyUCMbdaSQUVICDkVQHo0mR1CMSdv6JgCpROdRuSNePrkDK2FxewoaJlchvaSE4lWdMZNqxXAjaq00VpOR8CQl758JO3mSFgOpyrE4K60OdJD6W65vDvcemh8pAX1u1y2Fk\/6CzExUx5Rdw2BIS8RCEEAUFAEBAE2CEg5MVuyERgQUAQEAQEASEv0QFBQBAQBAQBdggIebEbMhFYEBAEBAFBQMhLdEAQEAQEAUGAHQJCXuyGrDyBbYdq1ZBxPTtDkQdfXbNJlIdIe0u2nIJYSo\/ki4tgzCu\/z7rzylbm+zge+KiXi5bZvrRVLgJCXuXizao1251P6sWHtrNERRx85UxeONC2u8KKwEZVJCEvyRbCamEpSFghr4KArGM1pkUx7ir5oi845EJeupUVd3GlDz0R8hLy8qFXodcp5BX6CFUsn04gcZc5mg7amq6f1y0PNW3S5ORklKcPs5\/jQ8lyN23aBHq2dN09pLaltmEiVd3ll+XAril\/IQ2X7nIldxbdEabnIKT3bKmnVDx0t6SNvEyZN3Ts9fExHaTW61HvEkNZVFfx73\/\/+2jM8CGXsmqp625mPfNHXP9vuOEGWLduXVQ3WbXz5s1rJR0mDOMOg1c8naT5AhEQ8ioQzDpWpS\/QJ0+ejBLZ4gJGi4m+SNHiZktJpC5s6uKn4od10kKI9amZ3vXFU31Pv+4ev9P78PLLL7cWQfXdtAQWR146oZjuBLPtmalyqAu\/rl+mXIb6rdB45Yn6qAu7bXzUMraUWC4yYj10W7UqQ5KMqrs1qf\/f\/\/734bvf\/W50QaeQVx1XIHufhLw6a7xT91a\/ZJGSwCK53HrrrVFyV7zMcceOHfDEE09Ei4ieiV1djGgxNCWs1X8x08L16KOPwqVLl2bdIGzqjC6v+stcl4tIN6u7M468dCvQRF56cEtc6ioTocQlEibZTHd8EQ5UxkQW+AMh6SoV2zirVqYpX6T+Y0e1xnRM6N9q\/0lukw7J9S6ppzjbF4S82A5dOYLTr\/NGo9G6sBH\/Pj4+DpR9Pe473U1mukfKtrel\/+p2cQfppIEyIsGqNxzrFk\/WBS8vebnIYcJGx1C9bNIUDKLjaCNxXaOSstrbLG7VmlatZJWYVJlNmhx3+WYcyWcdy3Jmk7RSJAJCXkWiWcO61IUSLaDDhw9HltbY2BjMnTu3td+BFhdaZUQS9OubiK63t7eFju3XtW0vRYU1zmVI5VTXIbk21fdM+3D4rmqBuAxlXrehixy2owc2ItCvZDH1w\/WCzSTy0gkmzoJSCU2\/M80kI7kld+7c2bbviWWFvFy0s\/5lhLzqP8a5e6hbCCoR6Hsipv0u1RrIYnmhxfXMM89ERGkiQ5vFgETa09PT5so0gREXUBAHXhx56e5L1ZVmC5U3yZHF8rrllltaQQxx+2JJZ\/Jc3ammepI+S7IWCfe4K2CwDHoA8IdRUl9yTwKpIDgEhLyCG5LwBNIJyhTJR4EBpl\/frnteNsuLPo8jCx01lQjU9k3kqVoFLpadbuHFHUi2kblKMCbMdKsmzZ6XaX9NHcO4PS8VYzUYIu5HSRJRUVSozeIm\/BDX4eHh6MdGnEvS5Vqb8GaRSFQ0AkJeRSNaw\/pU95G+76S7vuKITYUmbsG2\/epOc55JXax1Qoq7VFJ3u8VFIMZl2NDdkCbZXeSIi7ZzIUab2xBD9eOiQZPcj6ZowzRuQyQ0m1vSFkCCxyWS3IbU36IPgtdwWrPvkpAX+yH03wGVoEyLuSlqjaRKc84ryfLCOl0vbUwiOp04dFJ2aSeOvPS+2ORJkkN1m2H\/6QyVWr+pbp2YcDHHM3R4Tipp\/09f+HUZbWex0pKXSkRkuev7jq5uQ1N\/6Syd\/xkiLVSBQCnkZdsXUTusK5\/JfRPnvqoCPGlTEPCNgC0S03e7Ur8gEDoC3snL5hqx\/XJUAYsLDBD3QOiqJfIVgYCQVxEoSh11RMA7eemTz5Sp3JbFwZQCJm4jt44DJH3qbASEvDp7\/KX3dgS8k5fetL6XgN\/rEUa2g6ZYlkJj9VDkBQsWyDgLAoKAICAIdAgCpZGXSkjq5rgpmaoezkxpiNQsCa5nUDpkHKWbgoAgIAh0FAKlkZcekBGXcw1HQD0TggdNMRms6X4kl0OrHTWi0llBQBAQBDoAgdLIi7DULSbKj6fnwCuKvDA8mB603OQRBAQBQUAQsCPQ1dXFAp7SycslqahexmR5ubgNkbg2bNgAR48ejQZj\/fr1MDg4yGJgihTy\/fffhz\/+8Y\/wyU9+EubMmVNk1ezqEixmhiwULPruuw8aK1fCZIVzMxQsqp5QiAPexIBbNaGTmFfySrqJF12Hq1ev9hawgaQ1MDAAe\/bsiXLcoeXVidbX1NQUvPnmmywU0vfkFSxmEA4Fi\/mf\/zxMr1kD048\/7nv4rfWHgkVlAFxtGHE4e\/Ys3HnnnZ1NXqoFRWe21JQweo41Orl\/\/vz5tmss1DuZaK\/MdOmgPvBEXufOnYvIq1MfVMiJiYkoG3zov6Z8j5Fg0U5eQejF4sUAaHWNjPge\/ljyCgKLyhBoNsxpfni1vBCMKg8pC3nxU0jfc5fT5OwYLIS8fA+1c\/2c5od38kLU9AScptRPPtJDCXkJeemzltPkdF5xMhYMBgshr4wjWPxrweiEQ9dKIS8HObwUEfIS8hLysk+tYBYqIS8v61+WSoPRCQfhhbwcQOJehJNC+sZasJA9L5OOiV7w+6Er5OV7tQygfpmYAS7YohczCIjlFYA2CHkFMwgoSKLb8OJFgC9\/GeCNN7AwwF13zcgf911QvQQAm6zK5xe+9CX4xEsvQdcnP9mU\/tgxgOXLAe6\/H+AnPwGYNy97r154AeCBB9LV9dvfAtxzT7PN114DuOkmc\/tZ6rb1BEOxR0fh\/H33wV+\/8MJM5CV+jrKo458dDTZvBvOjRsgrGJ0JRiccEOlsy6su5HX5MsA3vgHw058CPP88wNe+1k5QADB93XXwkYMH4dqlS5vfXV3I4bHHAH7wAwdViSmShWBCIK8PPpjBTf\/xkg8RFm8Hs1AJeQWjL8HohAMiQl51sLxsZESkclUR3j98GOb83d8B2MjOQWGMRXySV1aZLO+1TU4hrzDO\/wl5Fazl2asT8sqOXaFvFu42VBfp228HePjhprz491dfBVi4cLZVg5+MjjY\/N7noNIJpc1+qliFaSFSPyUogNyDJgm7Aq9bYn7\/0Jfj4f\/4n\/O+3vw3X7Nw542ZsNNpddmSN0SioVpxKkNiP3\/2u6W5FuT772Xa3IZYlS9Bm2WW1vJB48QcHyr5vX7N9lGPRomZfPvWpGVcwfUYuScVteN2TT8K1X\/1q81169HEsVBvDqyyYhUrIKxjlCEYnHBARyyuN5aUTjQqwuvDpJKCWUwnMVo5IQyUvqkNfkOlznQxoEQeA9zZtgmseeAA+vnw5fAz78OtfN\/e7DEQ3S2dU8jHJi7LiQ3teTz3VJHV0Ycbtp+UlL5V0SOjbbgO4cAHgnXfMhCTk1Ta8wSxUQl4OS3U5RYLRCYfuCnllJS+yfmgRxgWTPqNFXiUasozoMxwcDBLATPdktVFd9BmWIfmSAitUV+DVRMQUkPGnbdtgemgI\/vq\/\/zva94Jf\/apJNkRMRMqqvK79QhlVi\/QTnwDYtSs5eKMI8iL5CVuURf9M7ZMesCFuQ3EbXl0kOS3aDut65iKccBDySiIv1bVm29vRgx9MwRD6PhNZKyY1M7nAXAIKqF20hs6ebboZn38eplavhksbN8L1\/\/ZvzYAO5Tu4915zsIfqJiRCsAV5mCzSJHmLIC9qwxR4Q5+p4yfkJZaXZVnntGhnZiaHFznhIOSVhbz0fRxavPVF3rZnpLrabAqFC\/PnPmcP5Te9R3L8\/d83v\/3Nb6J9oKlPfxom9+2DpY88AvCtbwH86U9Ntx628YUv2CPubP2y9d\/mHjXJmpe8VFIyEZWQV+JSFcxCJW7DxLEqq0AwOuHQ4c4mL93Vpp7zMS2uPiyvOHdg2rNmqqsPB\/\/qntbUNdfAb44dgzt27ICP4n6X8l10vssUZp\/V8vr5zwEOHJghR9vZKSEvh+npt0gwC5WQl9+BTlF7MDrhIHNnk5e6QNsiBtXPVfdYUXte6l6ZHjGI8tksQ9Pg6gEeVy0kVMj\/euMN+Ns9e+Bj4+PNN1XSTLvnZbO8qE49IISiMFWZQyMv3Up2mDzciwSzUNWMvCZhEo7CUVgP69mpSDA64YCckJdureigqYtaXLShSxQh1p0UvYdlTNGGSXtI+J5qSSr1kEIuO3MGPv7NbzZ7qMphimokHEzyJpEXvmuz5qjeJNxp34+CSwhfNVSeMnMU4TZEuWyRnA4TiWORYBaqmpAXktYADLRU4Rycg72wF7bCVsC\/c3iC0QkHsIS8ECTb4q0Thu2cl+76UwMbsH46n2U68xR3tiqt2xDbMlhRpJB3zJ8P165a1QwlN5Gh6zmvJPJCV6QeOalbXyGQV1fXjJyIiZCXw5LhoUgNyIuIC\/\/sgR44AkdaxIUW2B7Y4wG44qsU8ioe00w1Jh5STlurayaJIlMvpZXRUJ6TQhbQ3dgqBIsZeILBgjl56cSFRLUBNgB+vgW2wAhUd0N02vkUjE44CC6WlwNIrSJCXmnQCrIsp8npG8BgsGBMXkhQi2FxNFRocanEhf\/m4i4kXQtGJxyUX8jLASQhrzQghV2W0+T0jWQwWDAlL5W4iLzwT\/ycHnQfLoflvoeysPqD0QmHHnUWeY2kMN9NZZm+Twq5nDJvOCgG1Kj\/re6OjMD09DQ0LlyAHtzfintq2n+1y7FYlNn\/rVub6crUYxVlto+3Luh6kdD+JLwT7WnZnq0jEJEWWmJogUUPg\/WDcOjetWvmyiCX9aKCMp1FXvgLz\/U5Z4gOYvp+i7w2bHDtPUCN+t\/q9OLF0SKFTxcGa8Q9Ne2\/Tl5WLMrs\/+QkQM\/VBZ4ELLP9q+TVhkVM+6plZVOhxedmyAvLR9YXg\/WD5gfO\/8Q54r6aeCnZWeTlBcLwK+XkCvCNpmAxg3AwWDByG2LwBYa+04NWVRKZcdr7CkYnHBYCIS8HkLgX4aSQvrEWLIS8TDqWpBdIUHRmK42OUth8y3WY5uUKyibhUIFI1iaFvEIaDU+ycFJITxC0qhUshLzSkldW4sJ2cM+LU6YNTvNDyMv3ahlA\/ZwU0jdcgoWQVxryQuLCM1uY7gkfFzeh6lLEaEMuVhfKzWl+CHn5Xi0DqJ+TQvqGS7AQ8nIlL\/XwcRa9xDNetB\/GJVye0\/wQ8sqilcze4aSQvqEVLIS8XMjLRFxIQGSBJekpWVtquigOFhin+SHklaSFNfiek0L6hluwEPJKIq8Xu16MXIVFPZwOKnOaH0JeRWlowPVwUkjfMAoWQl5x5HWw7yCMdo22iqC1hdZTUji8Wqe+Lybk5WdWC3n5wTWoWmXBDnDBDkBDgtGLAM55nZ4+DaONUdjbM5M1I01whmk48f1BGJTEvJ50XcjLE7AhVRvMIhUAKIJFgEReMXmhVYUHjyndU17SIoQ5HU4mmTnNDyGvABZU3yJwUkjBwjcCQl4qwqbADDyXFZe3MM0IfQgfpileeVlOa4WQV+Xq4l8ATgrpGw3BQsiLEMDIQfXmY\/y8e7obGl2NQtSQW3YN7DSn+SHkVYiahl0JJ4X0jaRgIeSFCOg5Cu+dvjcKgy+KuLANbtk1hLx8rz4p6i\/8JuUUbYdUVBbsABfsABQkGL0occ9LT\/VU1P6WaTi53aIs5BXApGy5BY4ehYGBATh37hz06FcuBCSnb1GCWaR8d9ShfsEiQCIvibx872+Z1I9TmLyQl8MCUlYRsbyaSMuCHeCCXdYkiGknGL0ogbzyZszIMlwUKk9uyix1lP1OMDrh0HHZ83IAiXsRTgrpG2vBIkAi90xe+v4WRhPi\/laag8dZ9ZLbWS9O80PIK6tWMnqPk0L6hlWw6BzyynOVSVF6yO2sF6f5IeRVlJYGXA8nhfQNo2DRGeSVNyN8UXooe15FITm7HiEvf9gGU7Ms2AEu2AFoRzB6UbDbUHcTVgk1t3D5YHTCYdCs5HXixAno7+83VrFkyRIYHx+H3t5ehyaqKyIBG03sOSmkb20RLAIk8oLIKwQ3oaq\/Eirvdza3kde7774La9euhUOHDjm3umLFCjhw4AAsWLDA+Z2yCgp5CXnpuibkVU\/yCsVNSOjiXhdaXVwuoSS5Oc2PFnnpxLVt2zbYtGmTlWe2b98Omzdvjr4PlcCEvIS8hLzsPxWDWahyWl6mNE9l\/UA2tcMxLRRr8vrDH\/4Ad999N9x2223w7LPPwty5c53GH0nviSeegB07dgRnfQl5CXkJedWXvEJzEyLSaGmhu5CbxcWavMjyWrZsGWzcuDFyH2JWirGxMWcic2K7EgsJeQl5CXnVk7xCcxMiynh+bBEsiq5XobRTEm3ob8Gf5TZEwvre974HX\/\/614W8\/OFeas3BuIdK7bW5McGC\/55XSNGEqpahtYUuTPVBQsO9Ly4Pp\/nRIq8rV67A8PAw7N692wnnUPe5VOHF8hLLSyyv+lheIboJ4xZLJDO0vDg9LMkLAY4Lj9cHQMiLj0pyUkjfqAoWPC2vEN2ESbrKMXCD0\/wwnvOi\/a+i9rzOnDkDa9asgVOnTkXjbSI+l2hHnVyPHz8OuEdne8TyEstLLC\/+lleobsI48uJIXNgf9uSV9Isizfc2a04lMNv5MjVc31ZPHIEJeQl5CXnxJS9ubkJCmg4nU+JfJDIuT23IS7eYbFZT3MDQeTAiIpWo9u\/fH0U14iHndevWwdDQUBTdePLkySi7BxHcvHnzWvtx9I5er0kGIS8hLyEvnuTF1U04CIPRLc1kLUrAhj\/azpQeCsVJctlhGZWo1PJEPEhEq1evnkVMavAIvrdw4cLI7YgPpaUiYu3u7rZm+BDyEvIS8uJFXlytLXITItp7YW8ULi\/pofwRF9ZsJC+VPMjSITF0K8n1MDO9rxPaLbfc0iIvIji9\/VtvvTUiL5WoiLxUQtOhEvIS8hLy4kNekyPrYQAGSrlnq8hlVXUTovz4kAVWZDtl1MXebageWNZTRBGxTE5OZsppSFYXuQRxQCifos06w8AR1Y2IeRRJxkajYU0SLOQl5CXkxYO89g4CbBiZLGN9LqwNumgSXYNkbXEN1CBQ2JMXEdRnPvOZWfkN6TvsbNrsG2o+RCIqF9diXvI6cuRIdOAaLbdOfC5dugQTExNR6q+urq5OhKDVZ8FiZvhDwKLR1YCexQMwMjgJW0f4qGb3dHd0hgvnE1pb09PTbK0tFXXUibfeegv6+vqCXysS97x0tyERkMuelwqKSlxqnSby0t2GJvJK4zYkOdavXw+Dg4N8ZkhBkr733nvw9ttvw8033wxz5swpqFae1QgWM+NWNRZIXMNLh+FXNzUALa+s5IVEgnWV8WBbKxsrYXByEPb17IO9PXsBPxubGIv+5P6gTuD\/q1at4kNeaa9DSXNImfbJcGB10jPtrxUdsLFnz56W5dWJ1he6At58803AvcNOt7wEi5nltSosMChjH+yDH83\/USTMucWQi7zKIgx0Cb42\/VpkZW2ADTA1fyqyth6ZeqQsEby3gzpx9uxZuPPOO4NfK6xXoiSh5Epe6vks3YqjNvQgkPPnz7cFaJhC5emduKtbZM+riTAnP3aS3uX9XrBoJy90J5fpIjKFwGchL9xnwjyCdJYqr14kvU9BGRQCz\/W+rqR+cpofVrdhUiddvk\/Kl0hkJoeUXdDMXoaTQmbvpdubgkV15GXLlJGWvEwJcN1GP30pIin8E60tJEyOIfCuPec0P7ySl+mQswqibe8Ly5gsKkkP5aqC7eU4KWS2Hrq\/JViUT15oHeG5J4zIMz1pyct9tPOV7BRrS0WJ0\/zw7jbMpz753ha3YRM\/TgqZb8ST3xYsyiUvJCy0WOKe0MhLDYFH2ZF8uZ7bSp4RfH\/oCnmlHV2G5WXBLnfB5qIiPvUiTaaMkMgLrS393Bbex8X1ZuS0uuhTJ9LKklTeq9swqXHf34vlJZaXrmOcJqfv+eEDizSkRf0LgbwwzP2x04\/ByhtXwj1d90SidYq1xd5tGDdRaK\/JNcLQ96RzrV\/IS8hLyMs+W4omLyQuCmpwnaNYrkryIhfhvdP3wmhjNDq3xT1LRhrsOc8PJ8tLyCuPOlT\/btGLVPU9yi6BYFG8CzWLtaWOYFXkRZGEFFCC57eGuoaijPCd+nCaH0JeHaClnBTS93AIFsWSVxFXl5RNXmpABkVBouX1lYmvwKql4WeW8DlHOM0PIS+fmhBI3ZwU0jdkgkUx5JXX2qrK8sLACwzKwPNaSFxIZPjvVVOrovyfZR7Y9q3rWernND+cyCsLCCG8I3tesufF2afvew5lXagog3pR2S3KsLxUa8t0bUlWLHyPUdn1c8JByKts7aigPU4K6RsewSK75VWktVWW5eV6bYnoBb8fulbySkrtxCHyUCwvfgop5OUbgWzkZUvtVIS0WSwvJCV84qw\/cglSQAYRmSkgQ8iL31phJS\/1ChOTggp5FTFty6lDJma2Bbuc0amuFRe9yBr+nqZXWcgrrn4iKfwT97XwSTqz5YJFmj5xLcsJByN5udxSzGFwxPLi92vKt15xmpxVYuHLRWjqU1HkZYoixAANzJBBlpoNU9ELfmtFLHktW7Zs1k3KvidUkfULefFTyCLH31SXLFLJVmgR4e9pxjGJvFTisbkJTS5CSvXkIovoBb+1wkhetN+F3RkbG4O5c+e6jH9wZYS8+CmkbyWSRcpOXmVaW+o428gLCQktJ5QLQ9tND5VZBIuiCy5dXITyo8Y+yzjND+ueF11n8uijj8LatWt9ryle6hfyEvLSFYvT5PQyKZRKVSwaXQ3AEPKiwt\/TyG4jL0qQayMt3MfCMmrmd\/x3kotQyKvG5GW7HFLtsgRspJme1ZaVBTvZVVbtCFXTOurFwdMHYWLpBIx2jVYjRIbchkhQSFxoaeGZsyJuNZY5wu+Hbuye16FDh6wKLeRV2VxP3bBMTCEvk9IcnD4YWS1odVX5JO15kWxpQt\/T9kfmSE3IK+3Ah1pe3Ib8FNK3Lski1TwbRVkyfOPtUn8SeVEUIdZFKZ2SQt9d2lXLiF7wWyskw0ZaLWdYXiamWF6EQNGpnYqYDnEBG0hSac5rZZVH5oiQV1bd8fKeWF78FNKLIiiVduoiFZq1pY6zTl7qeS26Hwz3uTD0PUswhotOdape6NhwwqFleVGQBnbm6aefhoceeghkz8tF7cMvw0khfaPZiViEaG2ZyGvfSE8UiIHh8egexPD4IoIxXHSqE\/XChAsnHIS8XDSbeRlOCukb6k7CImRrSyevycHlACOzrypBi6uMp5P0Ig5PTjjInlcZM6PiNjgppG+oOgWL0K0tHGc6YLxn8VHYOwiwYWQy+qzoYAwXneoUvUjCghMObZbXE088ATt27IAFCxYk9bH1Pbobs7zn3ECOgrLnJXtenH36WVSfg7VFpIUkha7B9Yu3wtHBHpgcGQRTxvcsOKR9h9OinbZvacpzwmGW25D2uYaGhqypofTrUkI98yXkJeTVSeQVurWlkxaFvR9ZPAk9g1sARkbSrLOFluW0aBfaca0WWvh2AAAfhElEQVQyTji0uQ1dMmvowIVKXCinkJeQVyeQV+jWlk5aag7CKJ3T4gGAwUEhL5+s5Fg3W\/JS+3fixAno7+83dnnJkiUwPj4Ovb29jpBUU0zIS8ir7uSFbjfK7VfNLLO3qpIWXQiJpTGasC3sffFiIa9ABq8W5BUIlrnEEPIS8qoreYVsbVHQBWWEpwshZ5EWDY6QV651rsiXhbyKRDNHXUJeQl51JK9QrS31cDHKiKSFJEuJdJG8jI+QV45VrthXhbyKxTNzbUJeQl51Iq9QrS01vB2DRnBPK4oivJr93UpaYnllXtt8vSjk5QvZlPUKeQl51YW8yr7d2GWq5SYtIS8XmEstI+RVKtz2xoS8hLy4k1eI1paNtDKnchK3YSArJoCQVyBDIeQl5MWZvEKztug+LbrhmNyDmUlLLK9AVsoZMdiTF573evDBB2FkZGRWOLyawPfAgQOpsnGUPVJCXkJeHMkrNGuLogTxT3VPKzdpCXmVvSQmtlcL8lq7di00Go3Wea4zZ87AmjVr4NSpUxEAIR9OphES8hLy4kZeoVhb6hkt\/DsGYKQOxEhcKq8WELehK1Ley9WGvExXonA5oIyjLOQl5MWFvEKxtoi08BBxNIfShLxnXVqFvLIiV\/h77MmLENm+fTts3ry5BdDx48dh2bJlhQPmq0IhLyEvDuSFxEWXLvqaC0n1qme0sCy5B53OaSVVnvS9kFcSQqV9XxvyQsRwX2vdunURePv37wd0J3J5hLyEvEImrxCsre7pbhjqGoqyuZM8lHvQmhGj6AVAyKtoRDPXx5K80ibllT2vzPpR+oucFNI3OKFgUbW1hZbWw1MPw9KJpdDd1w0vdr0YZcRQ3Yb491IeIa9SYHZpJJT54SKr9UqUpJfZkdeGDUldmvn+yBFz2YEBtzpM77u+iy0U3D4qJAwMwPz587PLj2+69iGw\/kedVmRHPGKxKBh\/vX38N+4l2Z4Bi\/odcVQ\/0\/v6u5T1Ilqs5k+0REHC6jlyrlz9P3oUoKen+b8H\/Tfhb+pgSy9KGP\/YiVhx+0e3bIG+vj7o6upyWy8qKtU5Nylv3eoO8Z495rKuBGh63\/VdbLng9nFSTt93H3R3d7thUHD7UaMV9l9tf3p6OjqIGYuFp\/6jtRVHWjQ4Gyzqt8fx95f+PhLSuQ0zeQVVOdBtuLJrZbteeOq\/Vfn27gVYvnyGvMpuHwDa9KKC9tuwqbB9xOH1oSEhL7eV0l+pxD2vixcBvvxlgDfewNBEgLvu8ieM75qPHWsuALffDvDqqwALFzZbpM8B4M\/PPQcfHxqakeTxxwFGRwGefx7ga1\/LJ+ELLwA88ADA\/fcD\/OQnAPPmJdf3298C3HNPs9xrrwHcdJP5nSx1W1qfHh6Grh\/9CP7329+Ga3bubJZCPXj4YYCnnprBLVl65xJV7W2pQRj4d7qWBIMx8N+rplbBVya+Uv1CJW5DZ13yXZCl21AFRd3\/4hZhqPajo8jLRgREUADwf2vWwMeQCJBYiibuLAQTAnmRDGiVqqRf0CpRxe3GavomsrLUbBgYBo9ZMoJZqIS8CtK2\/NUEoxMOXTG6Da9cuQLDw8Pw+uuvs7h00tbPjiIvExldvgzwjW8A\/PSnEUQffOEL8NH\/+I+mdeFKHA5KFBXxSV6uMjiUmzU5PZFXFQEZavomNXIQ\/65mySCYglmohLwcNLecIsHohEN3jeTlEnnILmCDNoNVUNJaH4oLLqpGdZGZFkETQVCbjcaMq4wWfpJNdWGqMj72WNPNh4\/JzUlWFpb7wQ9aBPXBBx\/Ae3\/xF\/BXp0\/PvEd90d18iqUWtaO7FOl7fO93v2u6XLG9z3623W2I7xJxkjy6QroSqE6MSMro7kUM9+1rto9yLFrUxPRTn5pxB9NnV12SbW7Df\/iHpqtVfWyyOkwmLKK65hxfyVVMzYRBlz+Stad\/pzcUzEIl5JVLB4p8ORidcOiUkJfrnpdOMAQu7THhv2lBpf0b9R0iAZ00tm2bISR1wKi8Sl70vbYgt17TF\/lf\/zpanKcffhjeufZa6P3nf54hI53oNCvNuqDr5EYEh3\/SnhfuHeEeElp8cXtgeckLCUt\/brsN4MIFgHfemflG2QecfuQR6HrqqeaeV4HkVfa+lmk\/SyWtQRiMXINx4e7BLFRCXg5LdTlFgtEJh+52TrRhHsuLFllcEIlU1MWefq3rARDqQk9liGCwnjvuaAYsqPstugVHpIgLdVIwhP4uBiSMjsLlf\/1XePMv\/xK+sHkzfKS\/vxmYQORCFhzJpRKj2m8qR33SCVQlzk98AmDXLnd5sY9pAjbI8iKrD61M1SomrOkzRdY28kJ8croNqyItPFSMj54oF0mLvkua\/8EsVEJeSUNV2vfB6IRDj4W8XCwv236OHuH3m9803VBIMt\/\/PsA\/\/iPAhx82LQEkqJdeAvjud5sWCZIBut3QWjE9JhdYUkSk6pIkd1qjAZfGx+G\/Gg24Y8cO+Oj\/\/M+Mq41cl9gWufhsbkKdoHX3mskyTZK3CMuL2jC5gA0u2qLIiwIh6Kp7h7mWq4gpCIPaVve60jQSzEIl5JVm2LyWDUYnHHoZS14UuLF79+5WVUNDQzA2NgZz5851qL7aIoUFbNDCrC\/YNisJu417U4ODAPfe2wThxRcBnnwS4NFHZyytf\/93O3nhO7gwf+5z7uH8qjX4rW8BYHDGsmUw9eSTMHH2LPS\/+ipc8y\/\/0rS8fvjDGTkw+pDISyccve+6u5GG2ERerpZiVstL3Tc07SV6Iq8yIwh10nLdz3KZecEsVEJeLsNVSplgdMKht1by0q9AUevKmln+xIkT0N\/fD9u2bYNNmza1iacHiZjK0Pv0YlIYf+HkpS\/GprNVtLivXAlw8GC7hUWf6S7EuEU+bVCJTiKPPQZTjz8OExMT8Ld\/\/jPMufvuGdxJDpX0irC8fv5zTIo5Y2Hazs\/ltbxKJq8yIwj1RLloZdH5LJf9LIe5L6HyCkicFm2Xsc1ahhMOVvKijPI6idg+TwJLJSe9Tlt0o1pOJy4XAiuMvFz3vFAolTzI9Yef494WBRGQdWPaU9IJEd91cW0SIHpE5NGjMLVkSURed8yfD9euWjUjh0pUafe8bG5DIuKrwSKzDk2rihISecVYf2VGEBJpUeSgej4rzX5W0nzE74NZqMTychmuUsoEoxMOvY2NNuzp6ZnlIiRX4uTkZJRxfsGCBYnN6MSjkxdlrieX5MmTJyMLjcLx582bF507Q\/clZbZ3IdFU5GXrhR6ooJfTM1qohEQLuRpgoJc3Re9hG6Zow6Q9JHxPbf8qeU59+tMRefX9zd9A1z\/9U+vcV1u4vSmqkfqqElWS25D6jO\/a9tGoXlVWE\/5E\/r\/6VXsYvhoqT4Eeed2G9MMC5Uer8WrYO7npEpU8ZwGVtOgOraRQ95xNCnmJ5TVLhYS8FEjUK1XwJubx8fE2t6G6r0bEpH6GrsGFCxdGtzjjg+\/39vYCuTUxR52NRAslL2w87pwX9dkUhYjfqeej9PRJcWer0roN1favEsnU++83yQuTbWKwCAaJ6CRK8rue80qyvHAfLSmSLwTywn6r1vL998PkgR1RhnUkLt8PkRb+eQyOFe4ajJM\/mIVKLC\/fauZcfzA64SCxd7chEssvf\/nLyIJ7+eWXo7vBVMtLJyq87FIntFtvvTUiL5WoiLxUQtP7m0heDgDVoQgnhfSNdxwWZbsH0TW4CBZFpIXWlhqc4RsHrD8YvRDyKmO4ndoIRiccpC01YIOsMJW8bHkUyS2I1hi6L1U3Iroq6b1Go2FNYUXkdeTIkagO56zqDsBxKnLp0qXI8rrtttuCv+bAN64mLBpdjdIsLTWLO1p2+G8kMdzPomtKfGNA9YeiF1033QTT6FkZaZ5dq+IJBYsq+q62iTi89dZb1SdrdgCi1FD5qsiLcFi\/fj0MYvh6hz3vvfcevP3223DzzTfDnDlzOqz37d1VsfjjX\/0RRm8cbbvPyic4SFT4IFlGJNZYCSsaK6K\/V\/GEohd9990HjZUrYbLCuRkKFlXogdom4oD\/r1q1KvgfuqUeUnYlL91taLK80rgN9+zZ07K8OtH6QlfAm2++Ceh+Df2COd+TF7HYeXEnnPh\/J0ojLbVPmLLpLrgruo6k6icUvZj\/+c9Hltc07rdW9ISCRUXdbzWLOJw9exbuvPPO4NeKWTcpmyIMiwLURF6VBmwU1bHA6+Hkx\/YFpX41iK92TPXqeQjLbDuurWD0Qva8QlGJcPZBHRCZRV6HDh1qe40iAB3qSixiIi98SQ+VP3\/+fFuAhilU3laXKoQEbDTRCGaRStSQ4gvoV4MU34K9xqxpm8qSMRi9EPIqa8gT2wlGJxIlBWhzG6ph7aZ3816DYiOcyg4pOwBUhyKcFLIovMtOmEtyq+e1yg7ASItdMHoh5JV26LyVD0YnHHoYu+cVR2ZZiCzOWqokPZQDQHUowkkh8+JdJWnRDcV5+1DW+8HohZBXWUOe2E4wOpEoqWZ5JZWn8HUsl4W8kuov+ntxG3aO27AK0gp1L8t1HgWzUAl5uQ6Z93LB6IRDTxMPKdvqEPJyQDeQIpwUMi1kZR4sRtkoZRNGDGLkIOcnGL0Q8gpGjYLRCQdEEgM2qA5OV6GQzGJ51dfyqoK0isrm7jAvSykSzEIl5FXKeLs0EoxOOAhrJC8OVpVD30DIq37kVca1JGhdYTu+E+O66LDPMsEsVEJePoc5Vd3B6ISD1M6WF0dCE\/KqD3mVQVo0X8rOMegwT70UCWahEvLyMr5ZKg1GJxyEN+55mW5Q1uviQGZCXvzJq0zSwj2sKnIMOsxTL0WCWaiEvLyMb5ZKg9EJB+Gd00PphCbk5YBuIEU4KSRBVhZpcY8YzKNiweiFkFeeYSz03WB0wqFXseSlhsaL5eWAZqBFOClkWaTVN90HK7pWwAhUl8m8anUJRi+EvKpWhVb7weiEAyKpMmwsWbLEev2IQ1ulFxG3IR+3YRmkhVYWktbtp2+Hb974zeATj\/qeMMEsVEJevofauf5gdMJB4sSAjSJzGzrIU2gRIa\/wyQvvtNoH+6LLGH09qmtw\/tT8mVulu7p8Ncmi3mAWKiGvYPQlGJ1wQKTUrPIO8hRaRMgrTPIqK8M7XfKoHibmNDkLnQyGyoLBQsjL91A71x+MTjhI7Byw4VBXcEWEvMIirzIyvCcFYHCanL4nVDBYCHn5Hmrn+oPRCQeJhbwcQOJepGqFLIO0TFaWadyqxiIkXQoGCyGvYNQiGJ1wQETIywEk7kWqUkjfyXKTrCwhr3jNrUovZkkl5BXMEhOMTjggIuTlABL3ImUrpE\/SypsYt2wsQtadYLAQ8gpGTYLRCQdEhLwcQOJepCyF9E1aRSTGLQsLDjoTDBZCXsGoSzA64YCIkJcDSNyL+FZIX6TlIzGubyw46UowWAh5BaM2weiEAyJCXg4gcS\/iSyF9BWL4TIzrCwuOOhIMFkJewahPMDrhgIiQlwNI3IsUrZB0TmsrbI2uDini8WFlScCGBGy46mbRc8S13dDKccJByCs07fEgT5EKWXRGDCStLbCltFuJi8TCw1CVWmUwWIjlVeq4xzUWjE44ICLk5QAS9yJFKGSRuQfLsrLE8hLLy3XuFjFHXNsKuRwnHIS8QtakgmTLo5BFBmOUbWUJeQl5uU6hPHPEtQ0O5TjhIOTFQaNyyphFIYsirSqtLCEvIS\/XqZNljrjWzakcJxyEvDhpVkZZ0yhkURGEPiMGM8IQvZYGizztcHg3GCxkzysYdQlGJxwQEfJyAIl7EVeFxGtJNsCGzBGEoVlZYnmJ5eU6d13niGt9XMtxwkHIi6uWpZA7SSHR2sKwd4wkzPrgtSMYNYgEFvKThEXIshctWzBYiOVV9NBmri8YnXDogZCXA0jci9gUsoh9LSSrPbAHMKs7h4fT5PSNZzBYCHn5Hmrn+oPRCQeJhbwcQOJeRFfITiQtGkNOk9O33gWDhZCX76F2rj8YnXCQWMjLASTuRVSFbHQ1YAAGcu1rYYLcERhhCQunyekb4GCwEPLyPdTO9QejEw4SC3k5gMS9CCrkwdMHYWLpBIx2jWbqTqjRg2k7w2lypu1b2vLBYCHklXbovJUPRicceijk5QAS5yJ5XYR1IS1xG87W4mAWKiGvYJaYYHTCAREhLweQuBbB6MGsyXOz3FLMASdOk9M3nsFgIeTle6id6w9GJxwkFvJyAIlbkbR5CCm8Hd+js1ocwt6zjAunyZmlf2neCQYLIa80w+a1bDA64dBLIS8HkLgUSesiJKLCw8n4Lp7VwmAMLmHvWcaF0+TM0r807wSDhZBXmmHzWjYYnXDopZCXA0ihF8lKWnQvF7ezWnnGg9PkzNNPl3eDwULIy2W4SikTjE449FbIywGkkIukSelElhb2B\/fDQsjyXja2nCanb2yCwULIy\/dQO9cfjE44SCzk5QBSiEXSpHTqnu6GpVNLYcn8JVGofN0iCNOMD6fJmaZfWcoGg4WQV5bh8\/JOMDrh0DshLweQQiqSxkVIltYiWBRFHXYyadEYcpqcvvUuGCyEvHwPtXP9weiEg8RCXg4ghVAkD2mh5bWysRJ2de+Crq6uELpTmQycJqdvkILBQsjL91A71x+MTjhILOTlAFKVRSiowuW8ls3SemTqEZiYmIC+vj4hr6kpweKqQgezUAl5VbnEtLUdjE44ICLk5QBSVUVcDxmTOxDlNLkHOSmkb6wFixmEg8FCyMu32jvXH4xOOEgs5OUAUtlFXA8ZU7QgBW\/Y9rQ4KaRvrAULIS+TjoleNFHhhIOQl+\/VMkX9LqRFrsG74C44BsdaIe9xmd45KWQKuDIVFSyEvIS87FOH0\/wQ8sq0BBb7UhrSwshBJC083+UaPchJIYtFdnZtgoWQl5CXkJfvdSZ3\/UePHoWBgQE4d+4c9PSEdz097mntg30REdkeNQgDy1L+Qcw9iOmcXB5ZsANcsF0GznOZYPRC9rw8j7R79cHohIPIYnk5gFRkEYoejCMt1TWo7mdhzsEsuQc5KWSRWMsv7Hg0g9ELIS\/fau9cfzA64SCxkJcDSEUUoXNaZD2Z6lStrLSuwTgZOSlkEVgLFm4oBqMXQl5uA1ZCqWB0wqGvQl4OIOUp4pLGCUmL\/qOcg1mtLLE2mFgbeZSqoHeDWaiEvAoa0fzVBKMTDl1hRV4nTpyA\/v7+VreOHz8Oy5Yts3azqj0vFysLhaarR2jPyzUAw2Fc24pwUsi0fUtbXrCYQSwYLIS80qqxt\/LB6IRDD9mQl05c1Lc4AiuTvFz2skhmJCksjw8RFhKZr3u0OCmkg87mKiJYCHmJd8I+hTjNDxbkdeXKFRgeHobdu3fD\/v37Ye3atbB9+3bYvHkzbNu2DTZt2mQcDd\/kRRYW7U+5rqplEJYqCyeFdMUwaznBQshLyEvIK+v6kfq9M2fOwJo1a6L3xsfHobe3F+iz7u5uOHDgACxYsGBWvUWTF1lXRFZkPSV1SI0edA1vT6ozzfenT5+G0dFR2LJlS5BHBtL0JW9ZwWIGwWCwCMBtGAwWeRU85\/uccGBheZmIykRo+rjlIS8iJtyPQrIi4nLRDZWs1AsgXd71USYPDj7kqbJOwWIG\/WCwCIC8gsGiyskBAJxwYEFetN+1YsWKlpX17rvvRu7DRqPRssZs5HXkyBG7xdEDETERWaUlKty6okhBTNmE+1b475CeycnJ6LB2LA4hCexRFsFiBtxQsOgZGIDJ5csBtmzxOPLxVYeCRWUAXG2YcAg1sYOKT63JCwdi8eTi2fqA3JKGX5qxFdBKhHEMkPFm\/l21xkn7ggBjBM4BwN7oRgR5QkBg+fLl0Q\/d0B+25OXiNkTwN8CGxDHAfIH4kMXUspyQoIi4EmuRAoKAICAI8EcAU+mFmE5PR5YFeWUN2OCvRtIDQUAQEAQEARMCLMjLFCqPEYbr1q2LDZWXIRcEBAFBQBCoJwIsyAuhz3JIuZ5DJr0SBAQBQUAQYENeJgJLSg8lwysICAKCgCBQTwRYkVc9h0B6JQgIAoKAIJAWASGvtIhJeUFAEBAEBIHKEagleakBHojw0NAQjI2Nwdy5cysH3JcAaTPuoxwUxXnq1KlILPUQuC85y6g3CxYklyk4qAyZfbSRBQd97nSyTuj4dcI6oq4LfX19Qa+btSMvffLRolBnxcsSzGJ7h\/tilQULlTjU9ykJtA9i8V1nFhzqOneyYGF7p87rCOqkqgOh97V25KWnkrp48eKspL6+F44y68+acV\/Pyk\/ptg4dOtTK3F9mP4poKysW1LaKAX7Glbyy4qAfP3FNBFDE2PmqIysWND9oAT9\/\/nyt1xGTJ0bIy5dWWuo1XZVCn3FdjOIgzHKAW12k1YhN7jhlwULFlvpPn3HVl6w4UP\/rFMWbFwvSAducKXl589acamniDR54e4eQlze4zRWbFmCXu79KFrOw5rJm3NcFqMPkzIMFvXvTTTdF0Lz44otsLa8sOJCF8vrrr8PGjRujhQuf0BewpImUBQusk6xQ6v\/JkyejW9y5u9VteCF54TqJ\/cZrUbCvoY99rdyGts32OmfjyJpxX1diInjOkzMrFurCvXfvXnjuuefaLj5NWiBD+z4LDrrLVO1T6ItYHP5ZsKD6dEt8yZIl1hssQtOBPPIQZqGPu5BXnlEO4N08k9M0STm7jLJiQT9u0EW0evXqWbd2BzDMqUTIgoNKXnQ7uRqNylUvsmCBYNvInKsrOY0CCXmlQaugsjbLq85uQ9PkTLPRrv665D4xs2BBixS5iubNm1dL8krSCXXuEFHV4dhAFp1AXYgLaOJK5K7LrJCXK1IFl5OAjd7W+a3u7u7W5Z0mmMniwO\/qMCGzbM7bQqIJr9BdJ6ZxzYKDibzURZzrD5ssWNQ1oMl1qRXyckWq4HL6Ly2sPunG5YJFKLW6rBn363KeSQU7CxZ1JK8sOJDliTc16OHheIid64+bLFio75ALtQ5HSVwXJiEvV6QKLlfXg5ZxMCUdwqSJ12g0og3n66+\/vuUaM9XL9Vc29iUtFr29vW0Q1MFVlhUH2z4PR+tTHdQsOqF6JdS6OAc0uS61Ql6uSHkoJ+mh2t2AOnkh5HiWg9JC6UPAmbxMC7dqNehY1JW8suJQ17mjE5iLTujvcCdx16VWyMsVKSknCAgCgoAgIAikRKBWofIp+y7FBQFBQBAQBJgiIOTFdOBEbEFAEBAEOhkBIa9OHn3puyAgCAgCTBEQ8mI6cCK2ICAICAKdjICQVyePvvRdEBAEBAGmCAh5MR04bmLHJX7FvuiHYJPSGeXpv8+688hV9ruYjeaLX\/wiLFu2zNo0hc5PTk5G2VrwwUP\/eO9b3oPL2P7Pfvazjkh2W\/bYdkJ7Ql6dMMoB9DGJvFBE9XyZT4LxWXcAUCeKYEsFZXqRzvz4uNeK6qYsFomCSwFBQEFAyEvUoRQE4u4Lo3yUZV05IeR1pZVhJc56Uq+Kwcws+oHuvIqTdGA8b\/3yfr0REPKq9\/gG07s48jKlZDIRjMl6M2VKQJfWK6+8Art27YrcW65WnZ5RwUSmehmT1aCnFrJlc3jmmWei7OUoI7W1cOHCllvO1L56TQn2S21fxefw4cORS2737t1R\/005+kg5bCmPTBc5msZRTYZ9ww03AOZHxMcllRL327uDmWAdKIiQVwcOehVdTrqpWb+59vz581EKK3zwV7+6qOvyEzkkuSbJ9WUiRlv+O3UBtuW7UwlEv8CQZDW53fR+3H333XDhwoW2tF1q+zYZKW3R5cuXW8RnGmOUYeXKlbPK2EhGH5O5c+e23XNFuNv6jDIkpVSq80WxVcyzTmpTyKuTRrvCviaRl55PTScvFB3JTL3mJe7OJXXRpHJ6tnQiRnSHURlakHWCU8nTRoImGXXrBctQwAORnkpK+mdkfanJlE33beFnN954Y6tu6iu2Nzw8HFlgps\/i3Iam64XiLC\/VUiRSSnIFm+7bqlBNpWlGCAh5MRoszqLmJS\/d8jJZC7Y2dCIiklHJi7DVE9PS4msiJn08bJYZljO5BU0Wo\/4Z3QRA7cclU1atKpWUdAtKJTQX8lIDaZLchps2bYpgcd1XNLkmOeu5yF4eAkJe5WHd0S0lkVeS2xCtI5vbTHfJ0YJPAQa2rPoqedmIh0jn4sWL0N\/fH7uPE0de2JZqHakymgIX0t4EgBbbxo0bjWHsWcjLdjWMkFdHT+OgOi\/kFdRw1FeYJPLSN+6TfrmrgQtkhakuOdWiSLK8VKuO3Ha2d+JupzbtEekj6kJUSLouhGurWz+DlYW8sG5TMIWQV33nKLeeCXlxGzGm8saRl2l\/RCcPk+UTty+VZs\/L5EbUZTLteel9wjJ0TxqRp8vN3i6Epu55mSIH9T0vV7dh3N1tafe81MCVpB8fpMZc7o5iOu1qLbaQV62HN5zOJUUCoqRxh5Tjbn92jbZzCcbQETMFIehlTESpl4lzbbqQV5zb1NR\/V\/JCOW1BFSZiyWN5mSILJdownDnKTRIhL24jxlTeOPKKO8+k7kvpwRT4ne2ck37OK86NiMSguiFJnpdeegk2b97cRqout+vqoeOmgIe0e160fxfXvs26NbkzTf3VDyFnOecVF7BhIio558V0QgcgtpBXAIMgIhSDQNK+WjGtdE4tvjNs+K6\/c0aqM3sq5NWZ417LXgt5FT+sem7DIlsgy+6rX\/0qkMVWZP1SV70REPKq9\/h2VO+EvIofbrKOsOaxsTHALBtFPehGfPLJJyWrfFGAdlg9Ql4dNuDSXUFAEBAE6oDA\/wcUhqke7hYbOQAAAABJRU5ErkJggg==","height":260,"width":431}}
%---
%[output:0ff0e852]
%   data: {"dataType":"text","outputData":{"text":"Saved: C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\Results\\MO31456 Work_vs_Displacement_2025-06-26_18-35-21.pdf\n","truncated":false}}
%---
%[output:1ad69f23]
%   data: {"dataType":"text","outputData":{"text":"Generating compiled Force, Work, and Displacement CSV...\nCompiled data saved: C:\\Users\\rkase\\Desktop\\DPS V5 - WIP -  Test Files\\20211203 MO31456 PN1011457 DPS\\Results\\MO31456 Compiled_Force_Work_Disp.csv\n","truncated":false}}
%---
