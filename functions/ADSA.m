function result = ADSA(app, par, procImgBub, rectout_drop, procImgNed, rectout_ned)
% ADSA - Analyze Drop Shape Analysis
% Inputs:
%   app - GUI application handle
%   par - parameter structure containing needleSize, denDiff, temp
%   procImgBub - processed bubble/drop image (binary)
%   rectout_drop - drop region coordinates [x, y, width, height]
%   procImgNed - processed needle image (binary)
%   rectout_ned - needle region coordinates [x, y, width, height]
%
% Outputs:
%   result - struct containing surface tension, Bond number, and fit parameters

    arguments
        app                matlab.apps.AppBase
        par                (1,1) struct {mustHaveADSAParameters}
        procImgBub         (:,:) {mustBeBinaryLike}
        rectout_drop       (1,4) double
        procImgNed         (:,:) {mustBeBinaryLike}
        rectout_ned        (1,4) double
    end

    result = initialiseResult(par);

    ax = app.UIAxes_2;
    B = bwboundaries(procImgNed, 'noholes');
    if isempty(B)
        error('No edges detected');
    end
    lenB = cellfun(@(b) size(b,1), B);
    allX = zeros(sum(lenB), 1);
    allY = zeros(sum(lenB), 1);
    idx = cumsum([1; lenB(1:end-1)]);
    for k = 1:numel(B)
        boundary = B{k};
        allX(idx(k):idx(k)+lenB(k)-1) = boundary(:,2) + rectout_ned(1);
        allY(idx(k):idx(k)+lenB(k)-1) = boundary(:,1) + rectout_ned(2);
    end

    % Plot the needle boundary
    plot(ax, allX, allY, 'Color', [0.5 0.9 0.3], 'LineWidth', 2, 'DisplayName', 'Needle Fit');
    lgd = legend(ax);
    lgd.FontSize = 12;

    needle_pixel = max(allX) - min(allX);
    result.pix2mm = result.needleSize / needle_pixel;

    % Extract Bulb boundary 
    B = bwboundaries(procImgBub, 'noholes');
    [~,k] = max(cellfun(@numel,B));
    xy = B{k};
    x = xy(:,2) + rectout_drop(1);  % column coordinate
    y = xy(:,1) + rectout_drop(2);  % row coordinate
    
    % Plot on original image
    hold(ax, 'on');
    plot(ax, x, y, '.', 'Color', [0.2 0.2 0.8], 'MarkerSize', 5, 'DisplayName', 'Bulb boundary');    
    
    % Find apex & establish (r,z) coordinates 
    [~,idxApex] = min(y);   % apex at top
    z = (y - y(idxApex));

    x_c = median(x(abs(z) < 5));         % Median near apex as centerline
    r_px = abs(x - x_c);                 % Radius (pixels)
    z_px = z;                            % Height (pixels)

    % Keep one side only and sort by z, remove duplicates
    [zu, ia] = unique(z_px);
    ru = r_px(ia);
    mask = (zu >= 0);                    
    z_px = zu(mask); r_px = ru(mask);    
    
    % Fit circle near apex, estimate Ra (pixels)
    win = z_px <= 20;                    % Take near apex 20 px, adjustable
    [Ra_px, zc_px, ok] = fit_apex_circle(z_px(win), r_px(win));
    if ~ok
        error('Apex circle fit failed.');
    end

    % Draw apex circle
    theta = linspace(0, 2*pi, 200);
    r_circ = Ra_px * cos(theta);
    z_circ = zc_px + Ra_px * sin(theta);
    x_circ = x_c + r_circ;          % column coordinate
    y_circ = y(idxApex) + z_circ;   % row coordinate, convert back
    plot(ax, x_circ, y_circ, 'Color', [0.6 0.4 0.9], 'LineWidth', 2, 'DisplayName', 'Apex Circle');    

    % Convert pixels to meters 
    Ra = Ra_px * result.pix2mm / 1000;   % m
    z_m = z_px * result.pix2mm / 1000;
    r_m = r_px * result.pix2mm / 1000;

    % Define: given Bo -> solve shape equation -> calculate RMSE
    obj = @(Bo) profile_misfit(Bo, Ra, z_m, r_m);

    % Fit Bo
    % optBo = fminbnd(obj, 1e-3, 10);
    Bo0 = 1; 
    opts = optimoptions('fminunc', ...
        'Algorithm', 'quasi-newton', ...
        'SpecifyObjectiveGradient', true, ...
        'Display', 'off');
    [optBo, ~] = fminunc(obj, Bo0, opts);
    
    gamma = result.denDiff * 9.81 * Ra^2 / optBo * 1000;  % mN/m

    [model, ~] = drop_shape(optBo, Ra, max(z_m)*1.1);
    px_per_m  = 1000 / result.pix2mm; % 1 m corresponds to how many px
    r_px_model = model.r * px_per_m;     % radius (pixels)
    z_px_model = model.z * px_per_m;     % height (pixels, upward positive)

    y_model = y(idxApex) + z_px_model;
    x_model_R = x_c + r_px_model;   % right side
    x_model_L = x_c - r_px_model;   % left side (symmetric)

    % Theoretical curve (left and right sides, overlay on plot)
    plot(ax, x_model_R, y_model, 'r-', 'LineWidth', 1.5, 'DisplayName', sprintf('fit curve'));
    plot(ax, x_model_L, y_model, 'r-', 'LineWidth', 1.5, 'HandleVisibility', 'off');

    % set(ax, 'YDir', 'reverse');   % Image coordinates: y increases downward

    result.gamma = gamma;
    result.Bo = optBo;
    result.Ra = Ra;
    result.rmse = obj(optBo);
end

function [Ra_px, zc_px, ok] = fit_apex_circle(z_px, r_px)
    % Use r^2 + (z - c)^2 = R^2 to approximate apex segment, since apex region ~ circular
    ok = false; Ra_px = NaN; zc_px = NaN;
    if numel(z_px) < 5, return; end
    % Circle equation: r^2 + (z - zc)^2 = R^2
    % => r^2 = -z^2 + 2*zc*z + (R^2 - zc^2)
    A = [z_px, ones(size(z_px))];
    b = r_px.^2 + z_px.^2;
    x = A\b;                % x(1) = 2*zc, x(2) = R^2 - zc^2
    zc = x(1)/2;
    R2 = x(2) + zc^2;
    if R2 <= 0, return; end
    Ra_px = sqrt(R2);
    zc_px = zc;
    ok = true;
end

% function RMSE = profile_misfit(Bo, Ra, z_m, r_m)
%     model = drop_shape(Bo, Ra, max(z_m)*1.05);
%     % Interpolate r at model z points
%     r_interp = interp1(model.z, model.r, z_m, 'linear', 'extrap');
%     w = 1./max(1e-6, 1 + (z_m/mean(Ra)).^2);  % Apex weighting (optional)
%     RMSE = sqrt(mean(w .* (r_interp - r_m).^2));
% end

function [RMSE, dRMSE_dBo] = profile_misfit(Bo, Ra, z_m, r_m)
    zMax = max(z_m)*1.05;
    model = drop_shape(Bo, Ra, zMax);
    % Interpolate r at model z points
    r_interp = interp1(model.z, model.r, z_m, 'linear', 'extrap');
    w = 1./max(1e-6, 1 + (z_m/mean(Ra)).^2);  % Apex weighting (optional)
    RMSE = sqrt(mean(w .* (r_interp - r_m).^2));

    if nargout > 1
        h = 1e-4 * max(1, abs(Bo));
        model_p = drop_shape(Bo + h, Ra, zMax);
        r_interp_p = interp1(model_p.z, model_p.r, z_m, 'linear', 'extrap');
        RMSE_p = sqrt(mean(w .* (r_interp_p - r_m).^2));
        dRMSE_dBo = (RMSE_p - RMSE) / h;
    end
end

function [model, sol] = drop_shape(Bo, Ra, zMax)
    % Solve dimensionless shape equation, then multiply back to dimensional form
    s0 = 1e-4; 
    y0 = [s0; 0; 2*s0]; % Initial values for r', z', phi
    ode = @(s,y)[cos(y(3));
                sin(y(3));
                2 - sin(y(3))./max(y(1),1e-9) - Bo*y(2)];
    opts = odeset('RelTol',1e-7,'AbsTol',1e-9,'Events',@(s,y) stopAtZ(s,y,zMax/Ra));
    [s, y] = ode45(ode, [s0, 50], y0, opts);
    r = Ra*y(:,1);
    z = Ra*y(:,2);
    model.z = z; model.r = r;
    sol.s = s; sol.y = y;
end

function [value,isterminal,direction] = stopAtZ(~,y,zMax_nd)
    value = y(2) - zMax_nd; isterminal = 1; direction = 1;
end

function result = initialiseResult(par)
    result = struct( ...
        'needleSize', par.needleSize, ...
        'denDiff', par.denDiff, ...
        'temp', par.temp, ...
        'pix2mm', NaN, ...
        'gamma', NaN, ...
        'Bo', NaN, ...
        'Ra', NaN, ...
        'rmse', NaN);
end

function mustHaveADSAParameters(par)
    required = {'needleSize', 'denDiff', 'temp'};
    missing = required(~isfield(par, required));
    if ~isempty(missing)
        error('ADSA:MissingParameter', 'Missing required parameter(s): %s', strjoin(missing, ', '));
    end
end

function mustBeBinaryLike(value)
    validateattributes(value, {'logical', 'numeric'}, {'2d', 'nonempty'}, mfilename, 'binary image');
end 