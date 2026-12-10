%% Analisis de estabilidad de la medicion de la galga
% 1) Grabar 1-2 minutos con graficar_galga.m SIN carga y SIN tocar nada.
% 2) Correr este script y elegir el .csv. Separa la inestabilidad en:
%    deriva lenta, saltos, interferencia de red (50/60 Hz) y ruido aleatorio,
%    porque cada una tiene una causa distinta.
clear; clc; close all;

[f, p] = uigetfile("ensayo_*.csv", "Elegir ensayo sin carga");
if isequal(f, 0), return, end
d = readtable(fullfile(p, f));
t = d.t_s;
e = d.def_ue;                            % deformacion cruda [ue]
n = numel(e);
fs = 1/median(diff(t));
fprintf("Archivo: %s  |  %d muestras, %.1f s, fs = %.1f Hz\n\n", f, n, t(end), fs);

%% 1. Datos perdidos (huecos en el tiempo)
nHuecos = sum(diff(t) > 1.5/fs);

%% 2. Deriva lenta (ajuste lineal)
pp = polyfit(t, e, 1);
deriva = pp(1)*60;                       % ue por minuto
r = e - polyval(pp, t);                  % senal sin la deriva

%% 3. Saltos bruscos (diferencias entre muestras muy fuera de lo normal)
de = diff(r);
sigmaD = 1.4826*median(abs(de - median(de)));      % desviacion robusta
saltos = find(abs(de) > max(10*sigmaD, 5));
% agrupar saltos consecutivos como un solo evento
nSaltos = sum(diff([-10; saltos]) > 3);

%% 4. Espectro: buscar interferencia de la red electrica
w  = 0.5 - 0.5*cos(2*pi*(0:n-1)'/(n-1));             % ventana de Hann
A  = 2*abs(fft((r - mean(r)).*w))/sum(w);
fr = (0:n-1)'*fs/n;
mitad = fr > 0.5 & fr < fs/2;
A = A(mitad); fr = fr(mitad);
[aPico, iP] = max(A);
fPico = fr(iP);
aRed = max([0; A(abs(fr - 50) < 1.5 | abs(fr - 60) < 1.5)]);

%% 5. Ruido aleatorio
ruidoCrudo = std(r);
ruidoFilt  = std(movmean(r, max(1, round(0.1*fs))));  % promedio de 0.1 s

%% Resultados
fprintf("Deriva:            %7.2f ue/min\n", deriva);
fprintf("Saltos bruscos:    %7d\n", nSaltos);
fprintf("Ruido crudo:       %7.2f ue rms\n", ruidoCrudo);
fprintf("Ruido filtrado:    %7.2f ue rms (promedio 0.1 s)\n", ruidoFilt);
fprintf("Pico del espectro: %7.2f ue a %.1f Hz\n", aPico, fPico);
fprintf("Muestras perdidas: %7d huecos\n\n", nHuecos);

fprintf("DIAGNOSTICO:\n");
ok = true;
if abs(deriva) > 2
    ok = false;
    fprintf("- DERIVA alta: temperatura. Dejar el circuito encendido 10-15 min antes de la tara,\n" + ...
            "  proteger las galgas de corrientes de aire, luz y de la mano, revisar el pegado.\n");
end
if nSaltos > 0
    ok = false;
    fprintf("- SALTOS: contactos. Protoboard, cables dupont, soldaduras frias o cables que se mueven.\n" + ...
            "  El puente debe estar soldado; cualquier contacto dentro del puente produce saltos.\n");
end
if aRed > 0.5 && aRed >= 0.5*aPico
    ok = false;
    fprintf("- INTERFERENCIA DE RED (50/60 Hz): trenzar los cables de senal, desconectar el cargador\n" + ...
            "  del portatil, cables mas cortos, filtro RC en A0/A1.\n");
end
if ruidoCrudo > 3
    ok = false;
    fprintf("- RUIDO ALTO: cableado largo sin trenzar, GND no comun, alimentacion ruidosa del puente.\n");
end
if nHuecos > 0
    ok = false;
    fprintf("- DATOS PERDIDOS: MATLAB no alcanza a leer; cerrar otros programas o bajar los SPS.\n");
end
if ok
    fprintf("- La medicion sin carga es estable. Si con carga varia, revisar el montaje mecanico\n" + ...
            "  (apoyos flojos, la barra vibrando, carga que se balancea).\n");
end

%% Graficas
figure("Name", "Estabilidad");
subplot(2,1,1);
plot(t, e, "Color", [0.7 0.7 0.7]); hold on
plot(t, movmean(e, max(1, round(0.1*fs))), "b", "LineWidth", 1.2);
plot(t, polyval(pp, t), "r--", "LineWidth", 1.2);
plot(t(saltos+1), e(saltos+1), "ko", "MarkerSize", 8);
grid on; xlabel("Tiempo [s]"); ylabel("\mu\epsilon");
legend(["Crudo", "Promedio 0.1 s", "Deriva", "Saltos"], "Location", "best");
title(sprintf("Deriva %.2f \\mu\\epsilon/min  |  %d saltos", deriva, nSaltos));

subplot(2,1,2);
semilogy(fr, A); grid on
xlabel("Frecuencia [Hz]"); ylabel("Amplitud [\mu\epsilon]");
xline([50 60], "r:");
title(sprintf("Espectro (pico %.2f \\mu\\epsilon a %.1f Hz)", aPico, fPico));
