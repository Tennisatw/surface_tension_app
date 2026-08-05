function result = ADSADFO(app, par, procImgBub, rectout_drop, procImgNed, rectout_ned)
    
    % Derivative-Free Optimization(DFO)-based full-profile fitting for pendant drop
    % Optimizes x = [logBo, dz (m), log s_R] with Nelder Mead (fminsearch)

    arguments
        app                matlab.apps.AppBase
        par                (1,1) struct {mustHaveADSADFOParameters}
        procImgBub         (:,:) {mustBeBinaryLike}
        rectout_drop       (1,4) double
        procImgNed         (:,:) {mustBeBinaryLike}
        rectout_ned        (1,4) double
    end

    result = initialiseResult(par);

    g = 9.81;

    ax = app.UIAxes_2;

    % --- Needle boundary -> pixel size calibration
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
    result.pix2mm = result.needleSize / needle_pixel;  % mm per pixel

    % --- Drop boundary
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

    % Draw apex circle (for visualization)
    th = linspace(0,2*pi,200);
    r_circ = Ra_px * cos(th); z_circ = zc_px + Ra_px * sin(th);
    x_circ = x_c + r_circ; y_circ = y(idxApex) + z_circ;
    plot(ax, x_circ, y_circ, 'Color', [0.6 0.4 0.9], 'LineWidth', 2, 'DisplayName', 'Apex Circle');

    % --- Pixels -> meters
    px2m = (result.pix2mm / 1000);
    Ra0  = Ra_px * px2m;                 % m
    z_m  = z_px  * px2m;                 % m
    r_m  = r_px  * px2m;                 % m

    % --- Objective (DFO): x = [logBo, dz (m), log s_R]
    % Soft bounds (reasonable physics/registration safeguards)
    lb = [ log(1e-4),  -5*Ra0,  log(0.5) ];
    ub = [ log(50.0),  +5*Ra0,  log(2.0) ];

    w = 1 ./ max(1e-6, 1 + (z_m/mean(Ra0)).^2);  % gentle apex downweight

    obj = @(x) penalized_obj(x, lb, ub, @(x) ...
        profile_misfit_vec(x, Ra0, z_m, r_m, par.denDiff, g, w));

    % Initial guess
    x0 = [ log(0.5),  0.0,  log(1.0) ];

    % Derivative-free optimization (Nelder Mead)
    opts = optimset('Display','off','TolX',1e-6,'TolFun',1e-9,'MaxFunEvals',2000,'MaxIter',1000);
    xhat = fminsearch(obj, x0, opts);

    % Decode optimal params
    Bo_opt   = exp(xhat(1));
    dz_opt   = xhat(2);
    sR_opt   = exp(xhat(3));
    Ra_eff   = Ra0 * sR_opt;

    % Surface tension (mN/m)
    gamma_SI = par.denDiff * g * Ra_eff^2 / Bo_opt;   % N/m
    gamma_mN = gamma_SI * 1000;                       % mN/m

    % Generate model curve for overlay
    zMax = max(z_m + dz_opt)*1.1;
    [model, ~] = drop_shape(Bo_opt, Ra_eff, zMax);
    % sample at displayed pixel scale (for plotting)
    m2px = 1 / px2m;
    r_px_model = model.r * m2px;
    z_px_model = model.z * m2px;

    y_model = y(idxApex) + (z_px_model - dz_opt*m2px);  % subtract dz in px to align with image
    x_model_R = x_c + r_px_model;
    x_model_L = x_c - r_px_model;

    plot(ax, x_model_R, y_model, 'r-', 'LineWidth', 1.5, 'DisplayName', 'DFO fit');
    plot(ax, x_model_L, y_model, 'r-', 'LineWidth', 1.5, 'HandleVisibility','off');

    % --- Results
    result.gamma = gamma_mN;
    result.Bo = Bo_opt;
    result.Ra = Ra_eff;
    result.dz = dz_opt;
    result.sR = sR_opt;
    result.rmse = profile_misfit_vec(xhat, Ra0, z_m, r_m, par.denDiff, g, w); % unpenalized
end

function [Ra_px, zc_px, ok] = fit_apex_circle(z_px, r_px)
    ok = false; Ra_px = NaN; zc_px = NaN;
    if numel(z_px) < 5, return; end
    % Circle: r^2 + (z - zc)^2 = R^2  => r^2 + z^2 = 2*zc*z + (R^2 - zc^2)
    A = [z_px, ones(size(z_px))];
    b = r_px.^2 + z_px.^2;
    x = A\b;                         % x(1)=2*zc, x(2)=R^2 - zc^2
    zc = x(1)/2;
    R2 = x(2) + zc^2;
    if R2 <= 0, return; end
    Ra_px = sqrt(R2);
    zc_px = zc;
    ok = true;
end

function val = penalized_obj(x, lb, ub, f)
    % Soft bounds: quadratic penalty outside [lb,ub]
    p = 0;
    for i=1:numel(x)
        if x(i) < lb(i), p = p + (lb(i)-x(i))^2 * 1e6; end
        if x(i) > ub(i), p = p + (x(i)-ub(i))^2 * 1e6; end
    end
    val = f(x) + p;
end

function RMSE = profile_misfit_vec(x, Ra0, z_m, r_m, denDiff, g, w)
    % x = [logBo, dz (m), log s_R]
    Bo  = exp(x(1));
    dz  = x(2);
    sR  = exp(x(3));
    Ra  = Ra0 * sR;

    % Generate model to zMax covering shifted data range
    zMax = max(z_m + dz) * 1.05 + 5*Ra;
    model = drop_shape(Bo, Ra, zMax);

    % Interpolate model r at (z_m + dz)
    r_interp = interp1(model.z, model.r, z_m + dz, 'linear', 'extrap');

    % Robust weighted RMSE (downweight far-from-apex & mild Huberization)
    resid = r_interp - r_m;
    huber_delta = 0.25*Ra;                        % gentle outlier guard
    absr = abs(resid);
    rho  = (absr <= huber_delta).* (0.5*resid.^2) + ...
           (absr >  huber_delta).* (huber_delta*(absr - 0.5*huber_delta));
    RMSE = sqrt( sum(w .* rho) / sum(w) );
end

function [model, sol] = drop_shape(Bo, Ra, zMax)
    % Dimensionless axisymmetric Y-L shape ODE in terms of arc-length s:
    % y = [r_nd, z_nd, phi]; r' = cos(phi), z' = sin(phi),
    % phi' = 2 - sin(phi)/r_nd - Bo*z_nd
    s0 = 1e-4;
    y0 = [s0; 0; 2*s0];
    ode = @(s,y)[cos(y(3));
                 sin(y(3));
                 2 - sin(y(3))./max(y(1),1e-9) - Bo*y(2)];
    opts = odeset('RelTol',1e-7,'AbsTol',1e-9,'Events',@(s,y) stopAtZ(s,y,zMax/Ra));
    [s, Y] = ode45(ode, [s0, 50], y0, opts);
    r = Ra*Y(:,1); z = Ra*Y(:,2);
    model.z = z; model.r = r;
    sol.s = s; sol.y = Y;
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
        'dz', NaN, ...
        'sR', NaN, ...
        'rmse', NaN);
end

function mustHaveADSADFOParameters(par)
    required = {'needleSize', 'denDiff', 'temp'};
    missing = required(~isfield(par, required));
    if ~isempty(missing)
        error('ADSADFO:MissingParameter', 'Missing required parameter(s): %s', strjoin(missing, ', '));
    end
end

function mustBeBinaryLike(value)
    validateattributes(value, {'logical', 'numeric'}, {'2d', 'nonempty'}, mfilename, 'binary image');
end
