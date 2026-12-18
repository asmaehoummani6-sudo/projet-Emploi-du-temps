:- encoding(utf8).
%% ============================================================
%%  donnees.pl - Jeu de donnees d'exemple
%%  Les temps sont en MINUTES depuis minuit : 8h30 = 510, 12h = 720,
%%  14h = 840, 18h30 = 1110. Les durees aussi (1h30 = 90).
%% ============================================================

:- dynamic groupe/2, sous_groupe/2, salle/4, seance/6,
           indispo/4, preference/3, pause/2.

% groupe(Id, Effectif).
groupe(promo, 60).
groupe(g1, 30).
groupe(g2, 28).

% sous_groupe(Fils, Parent) : une seance de la promo bloque aussi g1 et g2.
sous_groupe(g1, promo).
sous_groupe(g2, promo).

% salle(Id, Nom, Capacite, Type).
salle(1, 'Amphi A',   120, amphi).
salle(2, 'Salle TD1',  40, td).
salle(3, 'Salle TD2',  35, td).
salle(4, 'Labo Info',  30, labo).

% seance(Id, Matiere, Enseignant, Groupe, TypeSalle, DureeEnMinutes).
seance(algo_cm,    algo,     dupont,  promo, amphi, 120).
seance(algo_td1,   algo,     dupont,  g1,    td,    120).
seance(algo_td2,   algo,     dupont,  g2,    td,    120).
seance(bd_cm,      bd,       martin,  promo, amphi, 120).
seance(bd_tp1,     bd,       martin,  g1,    labo,  120).
seance(bd_tp2,     bd,       martin,  g2,    labo,  120).
seance(maths_cm,   maths,    durand,  promo, amphi, 120).
seance(maths_td1,  maths,    durand,  g1,    td,    60).
seance(maths_td2,  maths,    durand,  g2,    td,    60).
seance(anglais_g1, anglais,  bernard, g1,    td,    60).
seance(anglais_g2, anglais,  bernard, g2,    td,    60).

% indispo(Enseignant, Jour, DebutMin, FinMin).
indispo(dupont, lundi,    510, 720).     % lundi 8h30-12h
indispo(martin, vendredi, 0,   1440).    % vendredi toute la journee

% preference(Enseignant, pas_avant | pas_apres, HeureEnMinutes)  - souhait.
preference(dupont,  pas_avant, 600).     % pas avant 10h
preference(bernard, pas_apres, 840).     % pas apres 14h

% pause(DebutMin, FinMin) : aucune seance ne peut la chevaucher.
pause(720, 840).                         % 12h - 14h
