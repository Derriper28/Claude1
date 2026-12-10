%% Deformacion en tiempo real - ESP32 + ADS1115 + puente de galgas
% Cerrar la figura para terminar. Los datos se guardan en un .csv MIENTRAS se mide
% (cada ~1 s), asi que no se pierden aunque se detenga con Ctrl+C o el boton Stop.
%
% UNIDADES: la deformacion es adimensional (alargamiento / longitud).
%   1 ue (microdeformacion) = 1e-6 = 1 micrometro por metro
%   1000 ue = 0.1 %  = 1 mm por METRO de barra (no 1 mm)
% Valores tipicos en el rango elastico: acero hasta ~1000-1500 ue,
% aluminio hasta ~3000-4000 ue.
clear; clc; close all;

%% Configuracion
puerto = "COM3";       % ver puertos con serialportlist("available")
baud   = 230400;       % igual que en el ESP32

Vex = 3.30;            % excitacion [V]: medirla EN EL PUENTE (entre E+ y E-) con multimetro
GF  = 2.0;             % factor de galga (hoja de datos de la galga)

% Como estan conectadas las galgas (debe coincidir con el montaje real):
%   "flexion4" : 4 galgas activas, 2 en traccion y 2 en compresion (flexion)  -> N = 4
%   "axial4"   : 2 galgas axiales + 2 transversales (Poisson), carga axial    -> N = 2(1+nu)
%   "flexion2" : medio puente, 1 galga arriba + 1 abajo + 2 resistencias fijas -> N = 2
%   "cuarto"   : 1 galga activa + 3 resistencias fijas                         -> N = 1
config = "flexion4";
nu     = 0.30;         % Poisson del material (acero ~0.30, aluminio ~0.33)

LSB = 0.256/32768;     % voltios por cuenta con GAIN_SIXTEEN (7.8125 uV)

tTara   = 3;           % segundos para calcular el cero (barra sin carga, sin tocar)
ventana = 10;          % segundos visibles en la grafica
nProm   = 25;          % muestras del promedio movil (25 a 250 SPS = 0.1 s)

% Carpeta donde se guarda el .csv: la misma del script (si no, la carpeta actual)
carpeta = fileparts(mfilename("fullpath"));
if strlength(carpeta) == 0, carpeta = pwd; end

switch config
    case "flexion4", N = 4;
    case "axial4",   N = 2*(1 + nu);
    case "flexion2", N = 2;
    case "cuarto",   N = 1;
    otherwise, error("config no reconocida: %s", config);
end
k = 4/(N*GF*Vex);      % pasa de voltaje del puente [V] a deformacion [-]
fprintf("Configuracion %s (N = %.2f): 1 cuenta = %.2f ue\n", config, N, LSB*k*1e6);

%% Conexion
s = serialport(puerto, baud);
pause(2);              % el ESP32 se reinicia al abrir el puerto
flush(s);
resto = "";

%% Tara (cero) y medida del ruido
fprintf("Calculando tara, no cargar ni tocar la barra...\n");
cT = [];
tic;
while toc < tTara
    [~, c, resto] = leerMuestras(s, resto);
    cT = [cT; c];
    pause(0.01);
end
if isempty(cT)
    clear s
    error("No llegaron datos. Revisar puerto, baudios y conexiones.");
end
offset = mean(cT);
ruido  = std(cT);
fprintf("Offset: %.1f cuentas = %.3f mV en el puente (%d muestras)\n", ...
        offset, offset*LSB*1e3, numel(cT));
fprintf("Ruido sin carga: %.1f cuentas rms = %.1f ue rms (sin filtrar)\n", ...
        ruido, ruido*LSB*k*1e6);
if any(abs(cT) >= 32760)
    warning("El ADC esta SATURADO en la tara: revisar cableado (A0/A1 sueltos?) o balance del puente.");
elseif ruido > 5
    warning("Ruido alto (> 5 cuentas). Revisar cables sueltos, trenzar los cables de senal, " + ...
            "GND comun y alejar de fuentes/motores.");
end

%% Grafica
fig = figure("Name", "Deformacion en tiempo real");
ax = axes(fig);
hCrudo = animatedline(ax, "Color", [0.75 0.75 0.75], "MaximumNumPoints", ceil(ventana*1000));
hFilt  = animatedline(ax, "Color", [0 0.35 0.75], "LineWidth", 1.5, "MaximumNumPoints", ceil(ventana*1000));
grid(ax, "on");
xlabel(ax, "Tiempo [s]");
ylabel(ax, "Deformacion [\mu\epsilon]  (1000 \mu\epsilon = 1 mm/m)");
legend(ax, ["Crudo", sprintf("Promedio %d muestras", nProm)], "Location", "northwest");

%% Archivo de datos: se crea ya y se va llenando durante la medicion
nombre  = "ensayo_" + string(datetime("now", "Format", "yyyyMMdd_HHmmss")) + ".csv";
archivo = fullfile(carpeta, nombre);
fid = fopen(archivo, "w");
if fid < 0
    clear s
    error("No se pudo crear %s. Revisar que la carpeta exista y se pueda escribir.", archivo);
end
fprintf(fid, "t_s,cuentas,def_ue,def_filtrada_ue\n");
fclose(fid);
fprintf("Guardando datos en:\n  %s\n", archivo);

tUlt = [];             % ultimos tiempos, solo para calcular fs
pend = [];             % muestras aun no escritas en el archivo
nGuardadas = 0;
tGuardado = tic;
t0 = [];
cola = [];             % ultimas muestras para continuar el promedio movil entre bloques

while isvalid(fig)
    [tus, c, resto] = leerMuestras(s, resto);
    if isempty(c)
        pause(0.005);
        continue
    end
    if isempty(t0)
        t0 = tus(1);
    end

    t  = (tus - t0)/1e6;                 % tiempo en s
    ue = (c - offset)*LSB*k*1e6;         % deformacion en microdeformaciones

    % Promedio movil (solo hacia atras, para que sirva en tiempo real)
    buf  = [cola; ue];
    uf   = movmean(buf, [nProm-1 0]);
    uf   = uf(numel(cola)+1:end);
    cola = buf(max(1, end-nProm+2):end);

    addpoints(hCrudo, t, ue);
    addpoints(hFilt,  t, uf);
    tUlt = [tUlt; t];
    tUlt = tUlt(max(1, end-50):end);

    % Guardar en el archivo cada ~1 s
    pend = [pend; t, c, ue, uf];
    if toc(tGuardado) > 1
        nGuardadas = nGuardadas + guardarBloque(archivo, pend);
        pend = [];
        tGuardado = tic;
    end

    xlim(ax, [max(0, t(end) - ventana), max(ventana, t(end))]);
    if numel(tUlt) > 50
        fs = 1/mean(diff(tUlt));
        vPuente = c(end)*LSB*1e3;        % mV en el puente SIN tara: comparable con multimetro
        txt = sprintf("fs = %.0f Hz  |  \\epsilon = %.1f \\mu\\epsilon  |  V_{puente} = %.3f mV", ...
                      fs, uf(end), vPuente);
        if any(abs(c) >= 32760)
            title(ax, "ADC SATURADO  |  " + txt, "Color", "r");
        else
            title(ax, txt, "Color", "k");
        end
    end
    drawnow limitrate
end

%% Cierre y guardado de lo que falte
nGuardadas = nGuardadas + guardarBloque(archivo, pend);
clear s
fprintf("Datos guardados en:\n  %s\n(%d muestras)\n", archivo, nGuardadas);

%% Agrega muestras al final del archivo (abre y cierra cada vez: nada queda a medias)
function n = guardarBloque(archivo, M)
    n = size(M, 1);
    if n == 0
        return
    end
    fid = fopen(archivo, "a");
    if fid < 0
        warning("No se pudo escribir en %s", archivo);
        n = 0;
        return
    end
    fprintf(fid, "%.6f,%d,%.3f,%.3f\n", M.');
    fclose(fid);
end

%% Lectura por bloques del puerto serial
function [tus, c, resto] = leerMuestras(s, resto)
    tus = [];
    c = [];
    nb = s.NumBytesAvailable;
    if nb == 0
        return
    end
    txt = resto + string(char(read(s, nb, "uint8")));
    lineas = split(txt, newline);
    resto = lineas(end);                 % la ultima linea puede venir incompleta
    lineas = strtrim(lineas(1:end-1));
    lineas = lineas(matches(lineas, regexpPattern("\d+,-?\d+")));  % descarta lineas con #
    if isempty(lineas)
        return
    end
    v = sscanf(char(join(lineas, ",")), '%f,');
    v = reshape(v, 2, []).';
    tus = v(:,1);
    c   = v(:,2);
end
