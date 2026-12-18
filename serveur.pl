:- encoding(utf8).
%% ============================================================
%%  serveur.pl - API HTTP/JSON au-dessus de planning.pl
%%  Lancer :  swipl serveur.pl      (port 8080)
%% ============================================================
:- use_module(library(http/thread_httpd)).
:- use_module(library(http/http_dispatch)).
:- use_module(library(http/http_json)).
:- use_module(library(http/http_files)).

:- consult(planning).

:- http_handler(root(api/donnees),       api_donnees,       [method(get)]).
:- http_handler(root(api/charger),       api_charger,       [method(post)]).
:- http_handler(root(api/planifier),     api_planifier,     [method(post)]).
:- http_handler(root(api/verifier),      api_verifier,      [method(post)]).
:- http_handler(root(api/valider),       api_valider,       [method(post)]).
:- http_handler(root(api/alternatives),  api_alternatives,  [method(post)]).
:- http_handler(root(api/expliquer),     api_expliquer,     [method(post)]).
:- http_handler(root(api/diagnostiquer), api_diagnostiquer, [method(post)]).

% Interface web : les fichiers du dossier web/ (index.html) sont servis
% sur http://localhost:8080/   Les routes /api/... restent prioritaires.
:- prolog_load_context(directory, Dir),
   atomic_list_concat([Dir, '/web'], Web),
   http_handler(root(.), http_reply_from_files(Web, []), [prefix]).

demarrer(Port) :-
    http_server(http_dispatch, [port(Port)]),
    format("Serveur Prolog demarre.~nOuvrez http://localhost:~w dans votre navigateur.~n", [Port]),
    atom_concat('http://localhost:', Port, Url),
    (   catch(www_open_url(Url), _, true) -> true ; true ).

:- initialization(demarrer(8080)).

%% ---------- Utilitaires ----------
% Toute erreur ou echec devient une reponse JSON {ok:false}.
securise(Goal) :-
    (   catch(Goal, E,
              ( format(string(M), "~p", [E]),
                reply_json_dict(_{ok:false, message:M}) ))
    ->  true
    ;   reply_json_dict(_{ok:false, message:"Echec interne du serveur"})
    ).

atome(X, A) :- ( string(X) -> atom_string(A, X) ; A = X ).

liste(D, K, L) :-
    (   get_dict(K, D, L0), is_list(L0) -> L = L0 ; L = [] ).

texte_violation(V, S) :-
    (   with_output_to(string(S), decrire(V)) -> true
    ;   format(string(S), "~w", [V]) ).

%% ---------- Conversion JSON <-> termes Prolog ----------
json_edt(D, edt(Id, Jour, A, B, R)) :-
    get_dict(id, D, I0),   atome(I0, Id),
    get_dict(jour, D, J0), atome(J0, Jour),
    get_dict(debut, D, A), get_dict(fin, D, B), get_dict(salle, D, R).

edt_json(edt(Id,Jour,A,B,R),
         _{id:Id, matiere:M, enseignant:E, groupe:G, type:T,
           jour:Jour, debut:A, fin:B, salle:R, salle_nom:Nom}) :-
    seance(Id, M, E, G, T, _),
    salle(R, Nom, _, _).

json_fixe(D, F) :-
    get_dict(id, D, I0),   atome(I0, Id),
    get_dict(jour, D, J0), atome(J0, Jour),
    get_dict(debut, D, H),
    (   get_dict(salle, D, S), integer(S)
    ->  F = fixe(Id, Jour, H, S)
    ;   F = fixe(Id, Jour, H) ).

plan_depuis(D, Plan) :-
    liste(D, plan, L),
    maplist(json_edt, L, Plan).

%% ---------- Chargement / export des donnees ----------
vider_donnees :-
    retractall(groupe(_,_)), retractall(sous_groupe(_,_)),
    retractall(salle(_,_,_,_)), retractall(seance(_,_,_,_,_,_)),
    retractall(indispo(_,_,_,_)), retractall(preference(_,_,_)),
    retractall(pause(_,_)).

charger_dict(D) :-
    vider_donnees,
    liste(D, groupes, Gs),      forall(member(G, Gs), ajouter_groupe(G)),
    liste(D, salles, Ss),       forall(member(S, Ss), ajouter_salle(S)),
    liste(D, seances, Es),      forall(member(E, Es), ajouter_seance(E)),
    liste(D, indispos, Is),     forall(member(I, Is), ajouter_indispo(I)),
    liste(D, preferences, Ps),  forall(member(P, Ps), ajouter_pref(P)),
    (   get_dict(pause, D, Pa), is_dict(Pa),
        get_dict(debut, Pa, PA), get_dict(fin, Pa, PB),
        integer(PA), integer(PB)
    ->  assertz(pause(PA, PB))
    ;   true ).

ajouter_groupe(G) :-
    get_dict(nom, G, N0), atome(N0, N),
    get_dict(effectif, G, Eff),
    assertz(groupe(N, Eff)),
    (   get_dict(parent, G, P0), string(P0), P0 \== ""
    ->  atome(P0, P), assertz(sous_groupe(N, P))
    ;   true ).

ajouter_salle(S) :-
    get_dict(id, S, Id), get_dict(nom, S, N0), atom_string(N, N0),
    get_dict(capacite, S, Cap),
    get_dict(type, S, T0), atome(T0, T),
    assertz(salle(Id, N, Cap, T)).

ajouter_seance(S) :-
    get_dict(id, S, I0),        atome(I0, Id),
    get_dict(matiere, S, M0),   atome(M0, M),
    get_dict(enseignant, S, E0),atome(E0, E),
    get_dict(groupe, S, G0),    atome(G0, G),
    get_dict(type, S, T0),      atome(T0, T),
    get_dict(duree, S, D),
    assertz(seance(Id, M, E, G, T, D)).

ajouter_indispo(I) :-
    get_dict(enseignant, I, E0), atome(E0, E),
    get_dict(jour, I, J0),       atome(J0, J),
    get_dict(debut, I, A), get_dict(fin, I, B),
    assertz(indispo(E, J, A, B)).

ajouter_pref(P) :-
    get_dict(enseignant, P, E0), atome(E0, E),
    get_dict(type, P, T0),       atome(T0, T),
    get_dict(heure, P, H),
    assertz(preference(E, T, H)).

config_json(_{jours:Js, debut:D, fin:F, pas:P}) :-
    nb_jours(N), M is N - 1,
    findall(J, ( between(0, M, I), jour_nom(I, J) ), Js),
    debut_journee(D), fin_journee(F), pas(P).

donnees_json(_{groupes:Gs, salles:Ss, seances:Es,
               indispos:Is, preferences:Ps, pause:Pa, config:Cfg}) :-
    config_json(Cfg),
    findall(_{nom:N, effectif:E, parent:P},
            ( groupe(N, E),
              ( sous_groupe(N, P0) -> P = P0 ; P = "" ) ), Gs),
    findall(_{id:I, nom:N, capacite:C, type:T}, salle(I,N,C,T), Ss),
    findall(_{id:I, matiere:M, enseignant:E, groupe:G, type:T, duree:D},
            seance(I,M,E,G,T,D), Es),
    findall(_{enseignant:E, jour:J, debut:A, fin:B}, indispo(E,J,A,B), Is),
    findall(_{enseignant:E, type:T, heure:H}, preference(E,T,H), Ps),
    (   pause(A0, B0) -> Pa = _{debut:A0, fin:B0} ; Pa = null ).

%% ---------- Points d'entree de l'API ----------
api_donnees(_) :-
    securise(( donnees_json(J), reply_json_dict(J) )).

api_charger(Req) :-
    securise(( http_read_json_dict(Req, D),
               charger_dict(D),
               aggregate_all(count, seance(_,_,_,_,_,_), N),
               reply_json_dict(_{ok:true, seances:N}) )).

api_planifier(Req) :-
    securise(( http_read_json_dict(Req, D),
               liste(D, fixes, Fs0), maplist(json_fixe, Fs0, Fixes),
               (   get_dict(optimal, D, true) -> Opt = true ; Opt = false ),
               (   resoudre(Opt, Fixes, Plan, Cout)
               ->  maplist(edt_json, Plan, PJ),
                   reply_json_dict(_{ok:true, plan:PJ, cout:Cout})
               ;   reply_json_dict(_{ok:false,
                       message:"Aucun planning ne satisfait toutes les contraintes."})
               ) )).

resoudre(true, Fixes, Plan, Cout) :-
    once(planifier_optimal(Plan, C, Fixes, 10)),
    ( integer(C) -> Cout = C ; Cout = null ).
resoudre(false, Fixes, Plan, null) :-
    once(planifier(Plan, Fixes)).

api_verifier(Req) :-
    securise(( http_read_json_dict(Req, D),
               plan_depuis(D, Plan),
               verifier(Plan, Vs),
               maplist(texte_violation, Vs, Ts),
               reply_json_dict(_{ok:true, violations:Ts}) )).

api_valider(Req) :-
    securise(( http_read_json_dict(Req, D),
               plan_depuis(D, Plan),
               get_dict(id, D, I0),   atome(I0, Id),
               get_dict(jour, D, J0), atome(J0, Jour),
               get_dict(debut, D, H), get_dict(salle, D, R),
               (   valider_deplacement(Plan, Id, Jour, H, R, Vs)
               ->  true
               ;   Vs = [inconnue(Id)] ),
               maplist(texte_violation, Vs, Ts),
               reply_json_dict(_{ok:true, violations:Ts}) )).

api_alternatives(Req) :-
    securise(( http_read_json_dict(Req, D),
               plan_depuis(D, Plan),
               get_dict(id, D, I0), atome(I0, Id),
               alternatives(Plan, Id, Alts),
               findall(_{jour:J, debut:H, salle:R, salle_nom:N},
                       ( member(J-H-R, Alts), salle(R, N, _, _) ), L),
               reply_json_dict(_{ok:true, alternatives:L}) )).

api_expliquer(Req) :-
    securise(( http_read_json_dict(Req, D),
               plan_depuis(D, Plan),
               get_dict(id, D, I0), atome(I0, Id),
               with_output_to(string(S), expliquer(Plan, Id)),
               reply_json_dict(_{ok:true, texte:S}) )).

api_diagnostiquer(Req) :-
    securise(( http_read_json_dict(Req, D),
               liste(D, fixes, Fs0), maplist(json_fixe, Fs0, Fixes),
               with_output_to(string(S), diagnostiquer(Fixes)),
               reply_json_dict(_{ok:true, texte:S}) )).
