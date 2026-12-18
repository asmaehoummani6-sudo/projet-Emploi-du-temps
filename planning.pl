:- encoding(utf8).
%% ============================================================
%%  planning.pl - Generation d'emplois du temps universitaires
%%  SWI-Prolog 9.x, CLP(FD)
%%
%%  Tous les temps (debut, fin, durees, indisponibilites, pause)
%%  sont exprimes en MINUTES (ex. 8h30 = 510, 1h30 = 90).
%%  Le solveur travaille en "cases" de pas(30) minutes.
%%
%%  Utilisation :
%%    ?- planifier(P), afficher(P), verifier(P, V).
%%    ?- planifier_optimal(P, Cout), afficher(P).
%%    ?- planifier(P, [fixe(algo_cm, mardi, 840)]).     % mardi 14h00
%%    ?- diagnostiquer.
%% ============================================================

:- use_module(library(clpfd)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(time)).

:- dynamic groupe/2, sous_groupe/2, salle/4, seance/6,
           indispo/4, preference/3, pause/2, exclue/1.

:- consult(donnees).

%% ------------------------------------------------------------
%% 1. Configuration de la semaine
%% ------------------------------------------------------------
nb_jours(6).              % lundi a samedi
debut_journee(480).       % 8h
fin_journee(1080).        % 18h
pas(30).                  % une case du solveur = 30 minutes

jour_nom(0, lundi).
jour_nom(1, mardi).
jour_nom(2, mercredi).
jour_nom(3, jeudi).
jour_nom(4, vendredi).
jour_nom(5, samedi).

% Nombre de cases par jour (ici (1080-480)/30 = 20)
nb_cases(N) :- debut_journee(D), fin_journee(F), pas(P), N is (F - D) // P.

% Duree en minutes -> nombre de cases (arrondi vers le haut)
duree_cases(Minutes, Cases) :- pas(P), Cases is (Minutes + P - 1) // P.

% Heure de debut en minutes -> indice de case dans la journee (doit tomber sur la grille)
minutes_case(Minutes, Case) :-
    debut_journee(D), pas(P),
    M is Minutes - D,
    M mod P =:= 0,
    Case is M // P.

% 510 -> '8h30', 720 -> '12h'
heure_txt(Min, Txt) :-
    H is Min // 60, M is Min mod 60,
    (   M =:= 0 -> format(atom(Txt), "~wh", [H])
    ;   M < 10  -> format(atom(Txt), "~wh0~w", [H, M])
    ;   format(atom(Txt), "~wh~w", [H, M])
    ).

% Representation interne : un debut S = Jour*NbCases + Case.
% Le planning final utilise des minutes reelles :
%   edt(Id, Jour, DebutMin, FinMin, IdSalle).

%% ------------------------------------------------------------
%% 2. Groupes : un groupe est en conflit avec lui-meme, son parent
%%    et ses sous-groupes.
%% ------------------------------------------------------------
ancetre(A, D) :- sous_groupe(D, A).
ancetre(A, D) :- sous_groupe(D, X), ancetre(A, X).

groupes_lies(G, G).
groupes_lies(G1, G2) :- ancetre(G1, G2).
groupes_lies(G1, G2) :- ancetre(G2, G1).

%% ------------------------------------------------------------
%% 3. Modele CLP(FD)
%%    v(Id, Ens, Groupe, DureeEnCases, Jour, Case, S, Salle)
%% ------------------------------------------------------------
creer_variable(Id, v(Id,E,G,D,Day,H,S,R)) :-
    seance(Id, _, E, G, T, DMin),
    groupe(G, Eff),
    duree_cases(DMin, D),
    nb_jours(NJ), nb_cases(NC),
    MaxJ is NJ - 1, MaxH is NC - D,
    MaxH >= 0,
    Day in 0..MaxJ,
    H in 0..MaxH,
    S #= Day*NC + H,
    findall(Rid, (salle(Rid,_,Cap,T), Cap >= Eff), Rs),
    Rs \== [],
    liste_domaine(Rs, Dom),
    R in Dom.

liste_domaine([X], X) :- !.
liste_domaine([X|Xs], X \/ D) :- liste_domaine(Xs, D).

% Pause et indisponibilites : on calcule la liste des debuts autorises
% (en Prolog ordinaire) et on restreint directement le domaine de S.
restreindre_creneaux(Familles, v(_,E,_,D,_,_,S,_)) :-
    nb_jours(NJ), nb_cases(NC), debut_journee(P0), pas(Pas),
    MaxJ is NJ - 1, MaxH is NC - D,
    (   memberchk(indispos, Familles) -> Indispos = oui ; Indispos = non ),
    findall(Sv,
            ( between(0, MaxJ, J), jour_nom(J, JN),
              between(0, MaxH, H),
              A is P0 + H*Pas, B is A + D*Pas,
              \+ ( pause(PA, PB), A < PB, PA < B ),
              \+ ( Indispos == oui,
                   indispo(E, JN, IA, IB), A < IB, IA < B ),
              Sv is J*NC + H ),
            L),
    L \== [],
    liste_domaine(L, Dom),
    S in Dom.

% Contraintes entre deux seances.
paires_de([], []).
paires_de([X|Xs], Ps) :-
    associer(X, Xs, P1),
    paires_de(Xs, P2),
    append(P1, P2, Ps).

associer(_, [], []).
associer(X, [Y|Ys], [X-Y|Zs]) :- associer(X, Ys, Zs).

% Familles : enseignants, groupes, salles, indispos
poser_paire(F, V1-V2) :-
    V1 = v(_,E1,G1,D1,_,_,S1,R1),
    V2 = v(_,E2,G2,D2,_,_,S2,R2),
    Chev #<==> (S1 #< S2 + D2 #/\ S2 #< S1 + D1),
    (   E1 == E2, memberchk(enseignants, F) -> Chev #= 0 ; true ),
    (   groupes_lies(G1, G2), memberchk(groupes, F) -> Chev #= 0 ; true ),
    (   memberchk(salles, F) -> #\ (Chev #/\ R1 #= R2) ; true ).

% Seances imposees par l'utilisateur (edition manuelle).
%   fixe(Id, Jour, DebutMinutes)  ou  fixe(Id, Jour, DebutMinutes, IdSalle)
appliquer_fixes([], _).
appliquer_fixes([F|Fs], Vs) :- appliquer_fixe(F, Vs), appliquer_fixes(Fs, Vs).

appliquer_fixe(fixe(Id,JN,Min), Vs) :-
    jour_nom(J, JN), minutes_case(Min, H),
    memberchk(v(Id,_,_,_,J,H,_,_), Vs).
appliquer_fixe(fixe(Id,JN,Min,Salle), Vs) :-
    jour_nom(J, JN), minutes_case(Min, H),
    memberchk(v(Id,_,_,_,J,H,_,Salle), Vs).

modele(Fixes, Familles, Vs) :-
    findall(Id, (seance(Id,_,_,_,_,_), \+ exclue(Id)), Ids),
    maplist(creer_variable, Ids, Vs),
    maplist(restreindre_creneaux(Familles), Vs),
    paires_de(Vs, Ps),
    maplist(poser_paire(Familles), Ps),
    appliquer_fixes(Fixes, Vs).

variables_decision(Vs, Vars) :-
    maplist(vars_de, Vs, Ls),
    append(Ls, Vars).
vars_de(v(_,_,_,_,Day,H,_,R), [Day,H,R]).

extraire(v(Id,_,_,_,Day,H,_,R), edt(Id,Jour,Deb,Fin,R)) :-
    jour_nom(Day, Jour),
    debut_journee(P0), pas(Pas),
    seance(Id, _, _, _, _, DMin),
    Deb is P0 + H*Pas,
    Fin is Deb + DMin.

%% ------------------------------------------------------------
%% 4. Resolution
%% ------------------------------------------------------------
toutes_familles([enseignants, groupes, salles, indispos]).

planifier(Plan) :- planifier(Plan, []).

planifier(Plan, Fixes) :-
    toutes_familles(F),
    planifier(Plan, Fixes, F).

planifier(Plan, Fixes, Familles) :-
    modele(Fixes, Familles, Vs),
    variables_decision(Vs, Vars),
    labeling([ff], Vars),
    maplist(extraire, Vs, Plan).

%% ------------------------------------------------------------
%% 5. Contraintes souples : optimisation
%%    - compacite : seances d'un meme groupe, le meme jour, proches
%%    - preferences des enseignants (poids 10 par violation)
%% ------------------------------------------------------------
termes_compacite([], []).
termes_compacite([V1-V2|Ps], Ts) :-
    V1 = v(_,_,G1,_,Day1,_,S1,_),
    V2 = v(_,_,G2,_,Day2,_,S2,_),
    (   groupes_lies(G1, G2)
    ->  Meme #<==> (Day1 #= Day2),
        T #= Meme * abs(S1 - S2),
        Ts = [T|Ts1]
    ;   Ts = Ts1
    ),
    termes_compacite(Ps, Ts1).

termes_preference([], []).
termes_preference([v(_,E,_,D,_,H,_,_)|Vs], Ts) :-
    debut_journee(P0), pas(Pas),
    findall(Type-Hr, (preference(E, Type, Hm), Hr is (Hm - P0) // Pas), Prefs),
    penalites(Prefs, D, H, Ts, Ts1),
    termes_preference(Vs, Ts1).

penalites([], _, _, Ts, Ts).
penalites([Type-Hr|Ps], D, H, [T|Ts0], Ts) :-
    penalite(Type, Hr, D, H, P),
    T #= 10 * P,
    penalites(Ps, D, H, Ts0, Ts).

penalite(pas_avant, Hr, _, H, P) :- P #<==> (H #< Hr).
penalite(pas_apres, Hr, D, H, P) :- P #<==> (H + D #> Hr).

cout(Vs, Cout) :-
    paires_de(Vs, Ps),
    termes_compacite(Ps, T1),
    termes_preference(Vs, T2),
    append(T1, T2, Ts),
    sum(Ts, #=, Cout).

% Optimisation "au mieux dans le temps imparti" : on trouve un premier
% planning, puis on cherche des plannings de cout strictement inferieur
% jusqu'a la fin du delai. On renvoie le meilleur trouve.
planifier_optimal(Plan, Cout) :-
    planifier_optimal(Plan, Cout, [], 10).

planifier_optimal(Plan, Cout, Fixes, Secondes) :-
    once(une_solution(Fixes, 1000000000, P0, C0)),
    nb_setval(edt_meilleur, sol(P0, C0)),
    (   C0 =:= 0
    ->  true
    ;   catch(call_with_time_limit(Secondes, ameliorer(Fixes, C0)),
              time_limit_exceeded, true)
    ),
    nb_getval(edt_meilleur, sol(Plan, Cout)).

ameliorer(Fixes, Borne) :-
    (   once(une_solution(Fixes, Borne, P, C))
    ->  nb_setval(edt_meilleur, sol(P, C)),
        (   C =:= 0 -> true ; ameliorer(Fixes, C) )
    ;   true
    ).

une_solution(Fixes, Borne, Plan, C) :-
    toutes_familles(F),
    modele(Fixes, F, Vs),
    cout(Vs, Cout),
    Cout #< Borne,
    variables_decision(Vs, Vars),
    labeling([ff], Vars),
    integer(Cout),
    C = Cout,
    maplist(extraire, Vs, Plan).

%% ------------------------------------------------------------
%% 6. Verification independante d'un planning (minutes reelles)
%%    Sert aussi a valider une modification manuelle.
%% ------------------------------------------------------------
verifier(Plan, Violations) :-
    findall(V, violation(Plan, V), Vs),
    sort(Vs, Violations).

violation(Plan, manquante(Id)) :-
    seance(Id,_,_,_,_,_),
    \+ member(edt(Id,_,_,_,_), Plan).
violation(Plan, conflit(Type, I1, I2)) :-
    member(edt(I1,J,A1,B1,R1), Plan),
    member(edt(I2,J,A2,B2,R2), Plan),
    I1 @< I2, A1 < B2, A2 < B1,
    seance(I1,_,E1,G1,_,_),
    seance(I2,_,E2,G2,_,_),
    (   E1 == E2, Type = enseignant
    ;   groupes_lies(G1, G2), Type = groupe
    ;   R1 == R2, Type = salle
    ).
violation(Plan, capacite(Id, Cap, Eff)) :-
    member(edt(Id,_,_,_,R), Plan),
    seance(Id,_,_,G,_,_),
    salle(R,_,Cap,_), groupe(G, Eff),
    Cap < Eff.
violation(Plan, type_salle(Id, TS, TC)) :-
    member(edt(Id,_,_,_,R), Plan),
    seance(Id,_,_,_,TC,_),
    salle(R,_,_,TS),
    TS \== TC.
violation(Plan, indisponible(Id, E)) :-
    member(edt(Id,J,A,B,_), Plan),
    seance(Id,_,E,_,_,_),
    indispo(E, J, H1, H2),
    A < H2, H1 < B.
violation(Plan, pause(Id)) :-
    pause(PA, PB),
    member(edt(Id,_,A,B,_), Plan),
    A < PB, PA < B.
violation(Plan, hors_horaires(Id)) :-
    member(edt(Id,_,A,B,_), Plan),
    debut_journee(P), fin_journee(Fin),
    ( A < P ; B > Fin ).
violation(Plan, duree_incorrecte(Id)) :-
    member(edt(Id,_,A,B,_), Plan),
    seance(Id,_,_,_,_,D),
    B - A =\= D.

%% ------------------------------------------------------------
%% 7. Edition manuelle
%% ------------------------------------------------------------
% Un deplacement est-il valide ? Violations = [] si oui.
valider_deplacement(Plan, Id, Jour, HDeb, Salle, Violations) :-
    seance(Id,_,_,_,_,D),
    HFin is HDeb + D,
    select(edt(Id,_,_,_,_), Plan, Reste),
    verifier([edt(Id,Jour,HDeb,HFin,Salle)|Reste], Violations).

% Tous les autres placements possibles d'une seance, le reste etant inchange.
alternatives(Plan, Id, Alts) :-
    seance(Id,_,_,_,_,DMin),
    duree_cases(DMin, D),
    nb_jours(NJ), nb_cases(NC), debut_journee(P0), pas(Pas),
    MaxJ is NJ - 1, MaxH is NC - D,
    findall(Jour-HD-R,
            ( between(0, MaxJ, J), jour_nom(J, Jour),
              between(0, MaxH, H), HD is P0 + H*Pas,
              salle(R,_,_,_),
              \+ member(edt(Id,Jour,HD,_,R), Plan),
              valider_deplacement(Plan, Id, Jour, HD, R, [])
            ),
            Alts).

% Replanifier le reste apres avoir impose un deplacement.
replanifier(Id, Jour, HDeb, Plan) :-
    planifier(Plan, [fixe(Id, Jour, HDeb)]).

%% ------------------------------------------------------------
%% 8. Explications
%% ------------------------------------------------------------
% 8a. Pourquoi cette seance est-elle placee ici ?
expliquer(Plan, Id) :-
    member(edt(Id,Jour,A,B,R), Plan), !,
    seance(Id, M, E, G, _, _),
    salle(R, Nom, Cap, TS),
    groupe(G, Eff),
    heure_txt(A, TA), heure_txt(B, TB),
    format("Seance ~w (~w) : ~w de ~w a ~w en ~w.~n", [Id,M,Jour,TA,TB,Nom]),
    format("  - Salle : capacite ~w >= effectif ~w (groupe ~w), type ~w conforme.~n",
           [Cap, Eff, G, TS]),
    valider_deplacement(Plan, Id, Jour, A, R, Vs),
    (   Vs == []
    ->  format("  - Aucun conflit : ni pour l'enseignant ~w, ni pour le groupe ~w, ni pour la salle.~n",
               [E, G]),
        format("  - Respect des indisponibilites de ~w et de la pause.~n", [E])
    ;   format("  - ATTENTION, violations : ~w~n", [Vs])
    ),
    alternatives(Plan, Id, Alts),
    length(Alts, N),
    format("  - ~w autre(s) placement(s) possible(s) sans toucher au reste.~n", [N]),
    (   N > 0
    ->  K is min(3, N),
        length(Ex, K),
        prefix(Ex, Alts),
        format("    Exemples : ~w~n", [Ex])
    ;   true
    ).
expliquer(_, Id) :-
    format("Seance ~w absente du planning.~n", [Id]).

% 8b. Pourquoi ce creneau precis est-il refuse ?  (HDeb en minutes)
pourquoi_pas(Plan, Id, Jour, HDeb) :-
    forall(salle(R, Nom, _, _),
           (   valider_deplacement(Plan, Id, Jour, HDeb, R, Vs)
           ->  (   Vs == []
               ->  format("Salle ~w : possible.~n", [Nom])
               ;   format("Salle ~w : refuse -> ", [Nom]),
                   forall(member(V, Vs), (decrire(V), write('; '))),
                   nl
               )
           ;   format("Seance ~w inconnue dans le plan.~n", [Id])
           )).

% 8c. Pourquoi n'y a-t-il aucun planning ?
diagnostiquer :- diagnostiquer([]).

diagnostiquer(Fixes) :-
    findall(P, probleme_local(P), Ps),
    (   Ps \== []
    ->  writeln("Problemes detectes avant meme la recherche :"),
        forall(member(P, Ps), ( write("  - "), decrire(P), nl ))
    ;   toutes_familles(Toutes),
        (   once(planifier(_, Fixes, Toutes))
        ->  writeln("Un planning existe : rien a diagnostiquer.")
        ;   writeln("Aucun planning ne satisfait toutes les contraintes."),
            diagnostic_familles(Fixes, Toutes),
            diagnostic_seances(Fixes, Toutes)
        )
    ).

% Quelle famille de contraintes, relachee seule, rend le probleme solvable ?
diagnostic_familles(Fixes, Toutes) :-
    findall(F,
            ( member(F, Toutes),
              select(F, Toutes, Reste),
              once(planifier(_, Fixes, Reste)) ),
            Fs),
    (   Fs \== []
    ->  forall(member(F, Fs),
               ( nom_famille(F, Nom),
                 format("  - Sans la contrainte ' ~w ', un planning existe : elle est en cause.~n",
                        [Nom]) ))
    ;   writeln("  - Aucune famille seule n'explique l'echec : conflit combine.")
    ).

% Quelle seance, retiree seule, rend le probleme solvable ?
diagnostic_seances(Fixes, Toutes) :-
    findall(Id,
            ( seance(Id,_,_,_,_,_), sans_cette_seance(Id, Fixes, Toutes) ),
            Ids),
    (   Ids \== []
    ->  writeln("Seances dont le retrait seul rend le probleme solvable :"),
        forall(member(Id, Ids),
               ( seance(Id, M, E, G, _, D),
                 format("  - ~w : ~w, enseignant ~w, groupe ~w, ~w min~n",
                        [Id, M, E, G, D]) ))
    ;   writeln("Le retrait d'une seule seance ne suffit pas : plusieurs causes.")
    ).

sans_cette_seance(Id, Fixes, Familles) :-
    setup_call_cleanup(
        assertz(exclue(Id)),
        once(planifier(_, Fixes, Familles)),
        retractall(exclue(Id))).

% Problemes detectables sans lancer la recherche (durees en minutes).
probleme_local(groupe_inconnu(Id, G)) :-
    seance(Id,_,_,G,_,_), \+ groupe(G, _).
probleme_local(sans_salle(Id, T, Eff)) :-
    seance(Id,_,_,G,T,_), groupe(G, Eff),
    \+ ( salle(_,_,C,T), C >= Eff ).
probleme_local(trop_longue(Id, D)) :-
    seance(Id,_,_,_,_,D), bloc_max(M), D > M.
probleme_local(aucun_creneau(Id, E)) :-
    seance(Id,_,E,_,_,D), \+ creneau_possible(E, D).
probleme_local(surcharge(enseignant, E, Total, Max)) :-
    findall(X, seance(_,_,X,_,_,_), Es0), sort(Es0, Es), member(E, Es),
    findall(D, seance(_,_,E,_,_,D), Ds), sum_list(Ds, Total),
    minutes_libres_ens(E, Max), Total > Max.
probleme_local(surcharge(groupe, G, Total, Max)) :-
    findall(X, seance(_,_,_,X,_,_), Gs0), sort(Gs0, Gs), member(G, Gs),
    findall(D, (seance(_,_,_,G2,_,D), groupes_lies(G2, G)), Ds),
    sum_list(Ds, Total),
    minutes_ouvrables(Max), Total > Max.
probleme_local(surcharge(salles, T, Total, Max)) :-
    findall(X, seance(_,_,_,_,X,_), Ts0), sort(Ts0, Ts), member(T, Ts),
    findall(D, seance(_,_,_,_,T,D), Ds), sum_list(Ds, Total),
    findall(r, salle(_,_,_,T), Rs), length(Rs, N),
    minutes_ouvrables(H), Max is N * H, Total > Max.

% Plus long bloc continu possible dans une journee (en minutes)
bloc_max(M) :-
    debut_journee(P), fin_journee(Fin),
    (   pause(A, B) -> M is max(A - P, Fin - B) ; M is Fin - P ).

% Une case de la semaine qui ne touche pas la pause : case_ouvrable(Jour, DebutMin)
case_ouvrable(JN, A) :-
    nb_jours(NJ), MaxJ is NJ - 1,
    nb_cases(NC), MaxC is NC - 1,
    debut_journee(P0), pas(Pas),
    between(0, MaxJ, J), jour_nom(J, JN),
    between(0, MaxC, C),
    A is P0 + C*Pas, B is A + Pas,
    \+ ( pause(PA, PB), A < PB, PA < B ).

minutes_ouvrables(N) :-
    findall(x, case_ouvrable(_, _), L),
    length(L, K), pas(Pas), N is K * Pas.

minutes_libres_ens(E, N) :-
    pas(Pas),
    findall(x,
            ( case_ouvrable(JN, A), B is A + Pas,
              \+ ( indispo(E, JN, IA, IB), A < IB, IA < B ) ),
            L),
    length(L, K), N is K * Pas.

creneau_possible(E, DMin) :-
    duree_cases(DMin, D),
    nb_jours(NJ), nb_cases(NC), debut_journee(P0), pas(Pas),
    MaxJ is NJ - 1, MaxH is NC - D, MaxH >= 0,
    between(0, MaxJ, J), jour_nom(J, JN),
    between(0, MaxH, H),
    A is P0 + H*Pas, B is A + D*Pas,
    \+ ( indispo(E, JN, A1, B1), A < B1, A1 < B ),
    \+ ( pause(A2, B2), A < B2, A2 < B ),
    !.

nom_famille(enseignants, "un enseignant ne peut etre a deux endroits a la fois").
nom_famille(groupes,     "un groupe ne peut avoir deux cours simultanes").
nom_famille(salles,      "une salle ne peut accueillir deux cours a la fois").
nom_famille(indispos,    "indisponibilites des enseignants").

decrire(groupe_inconnu(Id, G)) :-
    format("la seance ~w reference un groupe inconnu (~w)", [Id, G]).
decrire(sans_salle(Id, T, Eff)) :-
    format("la seance ~w (type ~w) n'a aucune salle assez grande pour ~w etudiants",
           [Id, T, Eff]).
decrire(trop_longue(Id, D)) :-
    format("la seance ~w dure ~w min : plus long que tout bloc libre d'une journee", [Id, D]).
decrire(aucun_creneau(Id, E)) :-
    format("la seance ~w : l'enseignant ~w n'a aucun creneau libre assez long", [Id, E]).
decrire(surcharge(Qui, X, Total, Max)) :-
    format("surcharge ~w ~w : ~w min a placer pour ~w min disponibles", [Qui, X, Total, Max]).
decrire(manquante(Id)) :-
    format("seance ~w non placee", [Id]).
decrire(conflit(Type, I1, I2)) :-
    format("conflit de ~w entre ~w et ~w", [Type, I1, I2]).
decrire(capacite(Id, Cap, Eff)) :-
    format("salle trop petite pour ~w (~w < ~w)", [Id, Cap, Eff]).
decrire(type_salle(Id, TS, TC)) :-
    format("mauvais type de salle pour ~w (~w au lieu de ~w)", [Id, TS, TC]).
decrire(indisponible(Id, E)) :-
    format("~w tombe sur une indisponibilite de ~w", [Id, E]).
decrire(pause(Id)) :-
    format("~w chevauche la pause", [Id]).
decrire(hors_horaires(Id)) :-
    format("~w sort des horaires de la journee", [Id]).
decrire(duree_incorrecte(Id)) :-
    format("duree incorrecte pour ~w", [Id]).

%% ------------------------------------------------------------
%% 9. Affichage et export
%% ------------------------------------------------------------
afficher(Plan) :-
    findall(k(J,A,Id)-E,
            ( member(E, Plan), E = edt(Id,JN,A,_,_), jour_nom(J, JN) ),
            L0),
    keysort(L0, L),
    forall(member(_-edt(Id,Jour,A,B,R), L),
           ( seance(Id, M, En, G, _, _),
             salle(R, Nom, _, _),
             heure_txt(A, TA), heure_txt(B, TB),
             format("~w ~w-~w  ~w  (~w, ~w, groupe ~w) en ~w~n",
                    [Jour, TA, TB, Id, M, En, G, Nom]) )).

exporter_csv(Plan, Fichier) :-
    setup_call_cleanup(
        open(Fichier, write, S, [encoding(utf8)]),
        ( format(S, "id,matiere,enseignant,groupe,jour,debut,fin,salle~n", []),
          forall(member(edt(Id,Jour,A,B,R), Plan),
                 ( seance(Id, M, E, G, _, _),
                   salle(R, Nom, _, _),
                   heure_txt(A, TA), heure_txt(B, TB),
                   format(S, "~w,~w,~w,~w,~w,~w,~w,~w~n",
                          [Id, M, E, G, Jour, TA, TB, Nom]) )) ),
        close(S)).
