:- encoding(utf8).
%% ============================================================
%%  tests.pl - Tests automatiques de planning.pl
%%  (a placer dans le dossier backend, avec planning.pl)
%%
%%    ?- [tests].     puis     ?- tester.
%%
%%  Les temps sont en minutes : 8h30 = 510, 9h = 540, 10h = 600,
%%  11h = 660, 14h = 840, 17h30 = 1050.
%%  Les tests supposent le jeu de donnees d'exemple (donnees.pl).
%% ============================================================

:- consult(planning).

%% ---------- Lanceur ----------
tester :-
    findall(N-G, test(N, G), Ts),
    maplist(executer, Ts, Rs),
    include(==(ok), Rs, Oks),
    length(Oks, NOk),
    length(Rs, Tot),
    format("~n~w / ~w tests reussis.~n", [NOk, Tot]).

executer(N-G, R) :-
    (   catch(once(G), E,
              ( format("  ERREUR ~w : ~p~n", [N, E]), fail ))
    ->  R = ok,    format("  OK      ~w~n", [N])
    ;   R = echec, format("  ECHEC   ~w~n", [N])
    ).

%% ---------- 1. Generation et verification ----------
test("planning genere sans aucune collision",
     ( planifier(P), verifier(P, V), V == [] )).

test("toutes les seances sont placees",
     ( findall(I, seance(I,_,_,_,_,_), L), length(L, N),
       planifier(P), length(P, N) )).

test("planning optimise valide",
     ( planifier_optimal(P, _, [], 5), verifier(P, []) )).

test("le samedi existe et la journee va de 8h a 18h",
     ( nb_jours(6), jour_nom(5, samedi),
       debut_journee(480), fin_journee(1080), nb_cases(20) )).

%% ---------- 2. Seances imposees (fixes) ----------
test("seance imposee valide acceptee (mardi 14h)",
     ( planifier(P, [fixe(algo_cm, mardi, 840)]),
       memberchk(edt(algo_cm, mardi, 840, 960, _), P) )).

test("seance imposee le samedi acceptee",
     ( planifier(P, [fixe(maths_td1, samedi, 600)]),
       memberchk(edt(maths_td1, samedi, 600, 660, _), P) )).

test("refus : enseignant indisponible (dupont, lundi 8h30)",
     \+ planifier(_, [fixe(algo_td1, lundi, 510)])).

test("refus : seance qui chevauche la pause (mardi 11h-13h)",
     \+ planifier(_, [fixe(algo_cm, mardi, 660)])).

test("refus : seance qui commence dans la pause (mardi 13h)",
     \+ planifier(_, [fixe(algo_cm, mardi, 780)])).

test("refus : seance qui depasse la fin de journee (17h30-19h30, apres 18h)",
     \+ planifier(_, [fixe(algo_cm, mardi, 1050)])).

test("refus : debut hors grille (mardi 10h15)",
     \+ planifier(_, [fixe(algo_cm, mardi, 615)])).

test("refus : meme enseignant, meme heure",
     \+ planifier(_, [fixe(algo_td1, mardi, 600), fixe(algo_td2, mardi, 600)])).

test("refus : cours de promo et TD de g1 en meme temps",
     \+ planifier(_, [fixe(algo_cm, mardi, 510), fixe(maths_td1, mardi, 540)])).

test("accepte : TD de g1 et de g2 en meme temps, salles differentes",
     ( planifier(P, [fixe(maths_td1, mardi, 540), fixe(anglais_g2, mardi, 540)]),
       memberchk(edt(maths_td1,_,_,_,R1), P),
       memberchk(edt(anglais_g2,_,_,_,R2), P),
       R1 \== R2 )).

test("refus : deux seances en meme temps dans la meme salle",
     \+ planifier(_, [fixe(maths_td1, mardi, 540, 2), fixe(anglais_g2, mardi, 540, 2)])).

%% ---------- 3. Verification de deplacements ----------
test("deplacement refuse : indisponibilite",
     ( planifier(P), valider_deplacement(P, algo_td1, lundi, 510, 2, V),
       memberchk(indisponible(algo_td1, dupont), V) )).

test("deplacement refuse : mauvais type de salle",
     ( planifier(P), valider_deplacement(P, algo_td1, mardi, 600, 1, V),
       memberchk(type_salle(algo_td1, amphi, td), V) )).

test("deplacement refuse : salle trop petite",
     ( planifier(P), valider_deplacement(P, algo_cm, mardi, 510, 2, V),
       memberchk(capacite(algo_cm, 40, 60), V) )).

test("deplacement refuse : pause",
     ( planifier(P), valider_deplacement(P, bd_cm, mardi, 660, 1, V),
       memberchk(pause(bd_cm), V) )).

test("deplacement refuse : hors horaires",
     ( planifier(P), valider_deplacement(P, bd_cm, mardi, 1050, 1, V),
       memberchk(hors_horaires(bd_cm), V) )).

test("verifier detecte une seance manquante",
     ( planifier(P), P = [_|Reste], verifier(Reste, V),
       memberchk(manquante(_), V) )).

test("les alternatives proposees sont toutes valides",
     ( planifier(P), alternatives(P, maths_td1, A), A \== [],
       forall(member(J-H-R, A),
              valider_deplacement(P, maths_td1, J, H, R, [])) )).

%% ---------- 4. Explications ----------
test("expliquer produit un texte",
     ( planifier(P), with_output_to(string(S), expliquer(P, algo_cm)),
       sub_string(S, _, _, _, "algo_cm") )).

test("pourquoi_pas cite l'enseignant indisponible",
     ( planifier(P), with_output_to(string(S), pourquoi_pas(P, algo_td1, lundi, 510)),
       sub_string(S, _, _, _, "dupont") )).

test("heure_txt : 510 -> 8h30, 720 -> 12h",
     ( heure_txt(510, A), heure_txt(720, B), A == '8h30', B == '12h' )).

%% ---------- 5. Diagnostic ----------
test("diagnostic : salle trop petite pour le groupe",
     setup_call_cleanup(
         ajouter_grand,
         ( \+ planifier(_),
           probleme_local(sans_salle(s_big, amphi, 500)),
           with_output_to(string(S), diagnostiquer),
           sub_string(S, _, _, _, "s_big") ),
         retirer_grand)).

test("diagnostic : enseignant surcharge (240 min pour 120 min libres)",
     setup_call_cleanup(
         scenario_surcharge,
         ( \+ planifier(_),
           probleme_local(surcharge(enseignant, rare, 240, 120)) ),
         retirer_rare)).

test("diagnostic : conflit combine, seances responsables trouvees",
     setup_call_cleanup(
         scenario_conflit,
         ( \+ planifier(_),
           \+ probleme_local(_),
           toutes_familles(F),
           sans_cette_seance(r1, [], F),
           sans_cette_seance(r2, [], F),
           with_output_to(string(S), diagnostiquer),
           sub_string(S, _, _, _, "Aucun planning") ),
         retirer_rare)).

%% ---------- 6. Export ----------
test("export CSV",
     ( planifier(P), tmp_file(edt, F), exporter_csv(P, F),
       read_file_to_string(F, S, []),
       sub_string(S, _, _, _, "algo_cm"),
       delete_file(F) )).

%% ---------- Scenarios de donnees (ajout puis retrait de faits) ----------
% Un groupe de 500 etudiants en amphi : aucune salle assez grande.
ajouter_grand :-
    assertz(groupe(grand, 500)),
    assertz(seance(s_big, big, durand, grand, amphi, 120)).
retirer_grand :-
    retractall(seance(s_big,_,_,_,_,_)),
    retractall(groupe(grand,_)).

% Enseignant disponible seulement le samedi de 16h a 18h (2 h par semaine).
indispos_sauf_samedi_soir(E) :-
    forall(member(J, [lundi,mardi,mercredi,jeudi,vendredi]),
           assertz(indispo(E, J, 0, 1440))),
    assertz(indispo(E, samedi, 0, 960)).

% 240 min de cours a placer pour 120 min de disponibilite : surcharge.
scenario_surcharge :-
    assertz(seance(r1, r, rare, g1, td, 120)),
    assertz(seance(r2, r, rare, g2, td, 120)),
    indispos_sauf_samedi_soir(rare).

% Deux enseignants libres seulement le samedi 16h-18h, pour le meme groupe :
% aucune surcharge visible, mais impossible de placer les deux seances.
scenario_conflit :-
    assertz(seance(r1, r, rare,  g1, td, 120)),
    assertz(seance(r2, r, rare2, g1, td, 120)),
    indispos_sauf_samedi_soir(rare),
    indispos_sauf_samedi_soir(rare2).

retirer_rare :-
    retractall(seance(r1,_,_,_,_,_)),
    retractall(seance(r2,_,_,_,_,_)),
    retractall(indispo(rare,_,_,_)),
    retractall(indispo(rare2,_,_,_)).
