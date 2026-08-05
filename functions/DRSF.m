function result = DRSF(app, par, procImgBub, rectout_drop, procImgNed, rectout_ned, varargin)
%DRSF Compute drop shape differential evaluation metrics.
%   result = DRSF(app, par, procImgBub, rectout_drop, procImgNed, rectout_ned)
%   analyses the processed droplet and needle masks and returns a structure
%   containing the derived geometric measurements and surface tension
%   estimates. Optional name/value pairs can be supplied, currently:
%     'PlotGeometry' (logical, default true) - plot computed geometry.
%
%   This function expects binary (logical) processed images and rectangle
%   outputs in [x y width height] format.

    arguments
        app                matlab.apps.AppBase
        par                (1,1) struct {mustHaveDRSFParameters}
        procImgBub         (:,:) {mustBeBinaryLike}
        rectout_drop       (1,4) double
        procImgNed         (:,:) {mustBeBinaryLike}
        rectout_ned        (1,4) double
    end

    arguments (Repeating)
        varargin
    end

    options = parseOptions(varargin{:});
    result = initialiseResult(par);

    [result, dropGeom] = findDropEdge(app, procImgBub, rectout_drop, result);
    [result, needleGeom] = findNeedleEdge(app, procImgNed, rectout_ned, result);

    if options.PlotGeometry && (dropGeom.isValid || needleGeom.isValid)
        plotDRSFGeometry(app.UIAxes_2, dropGeom, needleGeom);
    end
end

function [result, geom] = findDropEdge(app, img, rectout, result)
    geom = defaultDropGeometry();

    if ~any(img(:))
        app.OutputLabel.Text = 'Edge detection error: drop mask empty';
        return;
    end

    boundaries = bwboundaries(img, 'noholes');
    if isempty(boundaries)
        app.OutputLabel.Text = 'Edge detection error: no drop boundary found';
        return;
    end

    boundary = boundaries{1};
    x_dir = boundary(:,2) + rectout(1);
    y_dir = boundary(:,1) + rectout(2);

    % Retain points from the lower portion of the droplet.
    idxBottom = y_dir < rectout(4) / 2;
    x_tip = x_dir(idxBottom);
    y_tip = y_dir(idxBottom);
    if isempty(x_tip)
        app.OutputLabel.Text = 'Edge detection error: insufficient tip points';
        return;
    end

    result.DE = max(x_dir) - min(x_dir);

    tipPoints = [x_tip(:), y_tip(:)];
    try
        circle = CircleFitByTaubin(tipPoints);
    catch ME
        app.OutputLabel.Text = sprintf('Edge detection error: %s', ME.message);
        return;
    end

    centre = [circle(1), circle(2)];
    radius = circle(3);
    result.circRadi = radius;

    yCircMax = circle(2) + radius;
    mask = (y_dir >= yCircMax) & (y_dir < yCircMax + 1);
    x_selected = [];
    if any(mask)
        x_selected = x_dir(mask);
        xMax = max(x_selected);
        xMin = min(x_selected);
        result.DS = xMax - xMin;
    else
        result.DS = 0;
    end

    if result.DE == 0
        app.OutputLabel.Text = 'Edge detection error: zero DE width';
        return;
    end

    result.Sigma = result.DS / result.DE;
    result.beta = 0.12836 - 0.7577 * result.Sigma + 1.7713 * result.Sigma^2 - 0.5426 * result.Sigma^3;
    result.R0 = result.DE / (2 * (0.9987 + 2.5918 * result.beta - 23.235 * result.beta^2 + 52.533 * result.beta^3));

    geom.boundaryX = x_dir;
    geom.boundaryY = y_dir;
    geom.tipX = x_tip;
    geom.tipY = y_tip;
    geom.centre = centre;
    geom.xSpan = [min(x_dir), max(x_dir)];
    if isempty(x_selected)
        geom.dsSpan = [NaN, NaN];
    else
        geom.dsSpan = [min(x_selected), max(x_selected)];
    end
    geom.deY = centre(2);
    geom.dsY = centre(2) + result.DE / 2;
    geom.isValid = true;
end

function [result, geom] = findNeedleEdge(app, img, rectout, result)
    geom = defaultNeedleGeometry();

    if ~any(img(:))
        app.OutputLabel.Text = 'Needle detection error: mask empty';
        return;
    end

    boundaries = bwboundaries(img, 'noholes');
    if isempty(boundaries)
        app.OutputLabel.Text = 'Needle detection error: no edges detected';
        return;
    end

    withOffsets = cellfun(@(b) [b(:,2) + rectout(1), b(:,1) + rectout(2)], boundaries, 'UniformOutput', false);
    allPoints = vertcat(withOffsets{:});

    geom.x = allPoints(:,1);
    geom.y = allPoints(:,2);
    geom.isValid = true;

    needle_pixel = max(geom.x) - min(geom.x);
    if needle_pixel <= 0
        app.OutputLabel.Text = 'Needle detection error: invalid needle width';
        return;
    end

    result.pix2mm = result.needleSize / needle_pixel;

    g = gravitationalAcceleration();
    R0_m = result.R0 * result.pix2mm / 1000;
    circRadi_m = result.circRadi * result.pix2mm / 1000;

    if result.beta == 0
        app.OutputLabel.Text = 'Needle detection warning: beta is zero, γ cannot be computed';
        return;
    end

    result.gammaEdgeApprox = (result.denDiff * g * circRadi_m^2) / result.beta * 1000;
    result.gammaR0Beta = (result.denDiff * g * R0_m^2) / result.beta * 1000;
end

function plotDRSFGeometry(ax, dropGeom, needleGeom)
    if ~isvalid(ax)
        return;
    end

    holdState = ishold(ax);
    hold(ax, 'on');

    plottedHandles = gobjects(0);

    if dropGeom.isValid
        plottedHandles(end+1) = plot(ax, dropGeom.boundaryX, dropGeom.boundaryY, ...
            'Color', [0.4863 0.0118 0], 'LineWidth', 2, 'DisplayName', 'Drop Approx.');
        if ~isempty(dropGeom.tipX)
            plottedHandles(end+1) = plot(ax, dropGeom.tipX, dropGeom.tipY, 'o', ...
                'Color', [0.0431 0.4627 0.4706], 'LineWidth', 0.5, 'DisplayName', 'Drop Tip');
        end
        if ~any(isnan(dropGeom.xSpan)) && ~isnan(dropGeom.deY)
            plot(ax, dropGeom.xSpan, [dropGeom.deY dropGeom.deY], ...
                'Color', [0.9137 0.9255 0.1843], 'LineWidth', 4, 'DisplayName', 'De');
        end
        if ~any(isnan(dropGeom.dsSpan)) && ~isnan(dropGeom.dsY)
            plot(ax, dropGeom.dsSpan, [dropGeom.dsY dropGeom.dsY], ...
                'Color', [0.6431 0.1843 0.4235], 'LineWidth', 4, 'DisplayName', 'Ds');
        end
    end

    if needleGeom.isValid
        plottedHandles(end+1) = plot(ax, needleGeom.x, needleGeom.y, ...
            'Color', [0.5 0.9 0.3], 'LineWidth', 2, 'DisplayName', 'Needle Fit');
    end

    if ~isempty(plottedHandles)
        lgd = legend(ax);
        lgd.FontSize = 12;
    end

    if ~holdState
        hold(ax, 'off');
    end
end

function result = initialiseResult(par)
    result = struct( ...
        'needleSize', par.needleSize, ...
        'denDiff', par.denDiff, ...
        'temp', par.temp, ...
        'circRadi', NaN, ...
        'R0', NaN, ...
        'beta', NaN, ...
        'Sigma', NaN, ...
        'DE', NaN, ...
        'DS', NaN, ...
        'pix2mm', NaN, ...
        'gammaEdgeApprox', NaN, ...
        'gammaR0Beta', NaN);
end

function geom = defaultDropGeometry()
    geom = struct( ...
        'isValid', false, ...
        'boundaryX', [], ...
        'boundaryY', [], ...
        'tipX', [], ...
        'tipY', [], ...
        'centre', [NaN, NaN], ...
        'xSpan', [NaN, NaN], ...
        'dsSpan', [NaN, NaN], ...
        'deY', NaN, ...
        'dsY', NaN);
end

function geom = defaultNeedleGeometry()
    geom = struct( ...
        'isValid', false, ...
        'x', [], ...
        'y', []);
end

function g = gravitationalAcceleration()
    g = 9.81; % m/s^2
end

function options = parseOptions(varargin)
    options = struct('PlotGeometry', true);
    if isempty(varargin)
        return;
    end

    if mod(numel(varargin), 2) ~= 0
        error('DRSF:InvalidNameValue', 'Options must be provided as name/value pairs.');
    end

    validNames = ["PlotGeometry"];
    for idx = 1:2:numel(varargin)
        name = validatestring(varargin{idx}, validNames, mfilename, 'Name', idx);
        value = varargin{idx + 1};
        switch name
            case 'PlotGeometry'
                validateattributes(value, {'logical', 'numeric'}, {'scalar'}, mfilename, 'PlotGeometry');
                options.PlotGeometry = logical(value);
        end
    end
end

function mustHaveDRSFParameters(par)
    required = {'needleSize', 'denDiff', 'temp'};
    missing = required(~isfield(par, required));
    if ~isempty(missing)
        error('DRSF:MissingParameter', 'Missing required parameter(s): %s', strjoin(missing, ', '));
    end
end

function mustBeBinaryLike(value)
    validateattributes(value, {'logical', 'numeric'}, {'2d', 'nonempty'}, mfilename, 'binary image');
end
