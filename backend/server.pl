
:- use_module(library(http/thread_httpd)).
:- use_module(library(http/http_dispatch)).
:- use_module(library(http/http_json)).
:- use_module(library(http/http_cors)).
:- use_module(library(error)).

% ============================================================
% WAYPOINT AI - PATHFINDING API SERVER
% SWI-Prolog | Render Deployment
% ============================================================

% astar.pl is a legacy non-module file, so load it into this context.
:- consult(astar).

% Import the other module-based files.
:- use_module(nearest).
:- use_module(path_utils).
:- use_module(traffic).

% ============================================================
% SERVER CONFIGURATION
% ============================================================

% Allow cross-origin requests from the frontend.
:- set_setting(http:cors, [*]).

% API endpoints.
:- http_handler('/route', route_handler, []).
:- http_handler('/health', health_handler, []).

% Maximum allowed distance from a selected coordinate
% to the nearest supported road-network node.
maximum_snap_distance_km(1.5).

% ============================================================
% HEALTH CHECK
% ============================================================

% Used by Render to verify that the backend is running.
health_handler(_Request) :-
    reply_json_dict(_{
        status: ok,
        message: 'WayPoint AI backend is running'
    }).

% ============================================================
% START SERVER
% ============================================================

start_server :-
    % Use Render's assigned port when available.
    % Otherwise, use port 5000 for local development.
    (
        getenv('PORT', PortText)
    ->
        atom_number(PortText, Port)
    ;
        Port = 5000
    ),

    % Listen on all network interfaces.
    http_server(
        http_dispatch,
        [port('0.0.0.0':Port)]
    ),

    format(
        'WayPoint AI routing API running on port ~w~n',
        [Port]
    ),

    % Keep the server running.
    thread_get_message(_).

% ============================================================
% ROUTE REQUEST HANDLER
% ============================================================

route_handler(Request) :-
    cors_enable(Request, [methods([post, options])]),
    (
        memberchk(method(options), Request)
    ->
        format('Status: 204 No Content~n~n')
    ;
        catch(
            handle_route_request(Request),
            Error,
            handle_route_error(Error)
        )
    ).

% ============================================================
% PROCESS ROUTE REQUEST
% ============================================================

handle_route_request(Request) :-
    http_read_json_dict(Request, Data),

    % Extract coordinates.
    required_coordinate(Data, start_lat, StartLat),
    required_coordinate(Data, start_lon, StartLon),
    required_coordinate(Data, goal_lat, GoalLat),
    required_coordinate(Data, goal_lon, GoalLon),

    % Validate coordinates.
    validate_coordinates(StartLat, StartLon, start),
    validate_coordinates(GoalLat, GoalLon, destination),

    % Find nearest road-network nodes.
    nearest_node(
        StartLat,
        StartLon,
        StartNode,
        StartSnapKm
    ),

    nearest_node(
        GoalLat,
        GoalLon,
        GoalNode,
        GoalSnapKm
    ),

    maximum_snap_distance_km(MaxSnapKm),

    % Check whether starting point is supported.
    (
        StartSnapKm > MaxSnapKm
    ->
        format(
            atom(Message),
            'Your starting point is ~3f km from the supported road network. This graph currently covers Bahir Dar; select a point nearer to a mapped road.',
            [StartSnapKm]
        ),

        reply_json_dict(
            _{
                status: error,
                code: location_outside_graph,
                message: Message
            },
            [status(422)]
        )

    % Check whether destination is supported.
    ;
        GoalSnapKm > MaxSnapKm
    ->
        format(
            atom(Message),
            'The destination is ~3f km from the supported road network. Choose a destination nearer to a mapped road in the supported area.',
            [GoalSnapKm]
        ),

        reply_json_dict(
            _{
                status: error,
                code: destination_outside_graph,
                message: Message
            },
            [status(422)]
        )

    % Calculate route using A*.
    ;
        (
            astar(StartNode, GoalNode, Path, Cost)
        ->
            path_coordinates(Path, Coordinates),

            route_steps(Path, Steps),

            traffic_rule(Rule),

            TotalDistance is
                Cost + StartSnapKm + GoalSnapKm,

            Reply = json{
                status: success,
                cost_km: TotalDistance,
                road_distance_km: Cost,
                start_snap_km: StartSnapKm,
                goal_snap_km: GoalSnapKm,
                path: Path,
                coordinates: Coordinates,
                steps: Steps,
                traffic_rule: Rule
            },

            reply_json_dict(Reply)

        % No connected route found.
        ;
            reply_json_dict(
                _{
                    status: error,
                    code: no_path,
                    message: 'No connected driving route was found between these locations.'
                },
                [status(404)]
            )
        )
    ).

% ============================================================
% COORDINATE EXTRACTION
% ============================================================

required_coordinate(Data, Key, Value) :-
    (
        get_dict(Key, Data, Raw),
        number(Raw)
    ->
        Value is float(Raw)
    ;
        throw(
            error(
                domain_error(valid_coordinate, Key),
                _
            )
        )
    ).

% ============================================================
% COORDINATE VALIDATION
% ============================================================

validate_coordinates(Lat, Lon, Label) :-
    (
        Lat >= -90.0,
        Lat =< 90.0,
        Lon >= -180.0,
        Lon =< 180.0
    ->
        true
    ;
        throw(
            error(
                domain_error(geographic_coordinates, Label),
                _
            )
        )
    ).

% ============================================================
% ERROR HANDLING
% ============================================================

handle_route_error(Error) :-
    message_to_string(Error, Message),

    print_message(error, Error),

    reply_json_dict(
        _{
            status: error,
            code: invalid_request,
            message: Message
        },
        [status(400)]
    ).
