with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Lw;            use Lw;
with Lw.Rows;       use Lw.Rows;
with Lw.Table_Rows; use Lw.Table_Rows;

package body Node_Laws is

   package Nodes is new Rows_Of (Node_Row, T_Node);
   package Terminals is new Rows_Of (Terminal_Row, T_Terminal);
   package Wires is new Rows_Of (Wire_Row, T_Wire);
   package Wire_Ends is new Rows_Of (Wire_End_Row, T_Wire_End);
   package Segments is new Rows_Of (Wire_Segment_Row, T_Wire_Segment);
   package Objects is new Rows_Of (Object_Row, T_Object);
   package Structures is new Rows_Of (Structure_Row, T_Structure);
   package Constants is new Rows_Of (Constant_Row, T_Constant);
   package Controls is new Rows_Of (Control_Row, T_Control);

   Node_Structure : constant := 3;
   Node_Constant : constant := 4;
   Node_Panel_Terminal : constant := 6;
   Node_Border : constant := 7;

   Route_None : constant := 0;
   Route_Stub : constant := 3;
   End_None   : constant := 0;
   Wire_Type_Known : constant := 1;
   Min_Wire_Depth : constant := 1;
   Max_Wire_Depth : constant := 6;
   Basic_Snippet : constant String := "/rcpacini__LabVIEW-VI-Snippet/Examples/Snippets/basic.png";

   type Run is record
      From_X, From_Y, To_X, To_Y : I32;
   end record;

   type Run_List is array (Natural range <>) of Run;

   Basic_Segments : constant Run_List :=
     [(74, 9, 102, 9), (102, 9, 102, 21), (102, 21, 106, 21), (74, 43, 102, 43), (102, 43, 102, 31),
      (102, 31, 106, 31), (122, 26, 159, 26)];

   function In_Run (Row, First, N : U32) return Boolean is (Row >= First and then Row - First < N);

   function Last (N : U32) return Row_Index'Base is (Row_Index'Base (N) - 1);

   function Tables (List : Table_List) return Table_List_Ref is (new Table_List'(List));

   procedure Node_Terminals_Owned (C : in out Context) is
      Nn, Nt : U32;
      D      : constant Nodes.Row_Access := Nodes.Get (C, Nn);
      T      : constant Terminals.Row_Access := Terminals.Get (C, Nt);
      Next   : U32 := 0;
      X      : Terminal_Row;
   begin
      for I in 0 .. Last (Nn) loop
         if D (I).Terminals_Count /= 0 then
            if D (I).Terminals_First /= Next then
               Fail (C, T_Node, U32 (I), "terminals start at " & Img (U64 (D (I).Terminals_First)) & ", not "
                     & Img (U64 (Next)));
            end if;
            Next := D (I).Terminals_First + D (I).Terminals_Count;
            for K in 0 .. Last (D (I).Terminals_Count) loop
               X := T (Row_Index (D (I).Terminals_First) + K);
               if X.Node /= U32 (I) or else X.Index /= U32 (K) then
                  Fail (C, T_Terminal, D (I).Terminals_First + U32 (K), "node " & Img (U64 (X.Node)) & " index "
                        & Img (U64 (X.Index)) & " in the run of node " & Img (U64 (I)) & " at " & Img (U64 (K)));
               end if;
            end loop;
         end if;
      end loop;
      if Next /= Nt then
         Fail (C, T_Terminal, Next, Img (U64 (Nt - Next)) & " terminals after the last node's run");
      end if;
   end Node_Terminals_Owned;

   procedure Node_Kinds (C : in out Context) is
      Nn : U32;
      D  : constant Nodes.Row_Access := Nodes.Get (C, Nn);
   begin
      for I in 0 .. Last (Nn) loop
         Tally (C, U64 (D (I).Kind));
      end loop;
   end Node_Kinds;

   procedure Terminal_Roles (C : in out Context) is
      Nt : U32;
      T  : constant Terminals.Row_Access := Terminals.Get (C, Nt);
   begin
      for I in 0 .. Last (Nt) loop
         Tally (C, U64 (T (I).Role));
      end loop;
   end Terminal_Roles;

   procedure Wire_Ends_Owned (C : in out Context) is
      Nw, Ne, Nt, No : U32;
      W              : constant Wires.Row_Access := Wires.Get (C, Nw);
      E              : constant Wire_Ends.Row_Access := Wire_Ends.Get (C, Ne);
      T              : constant Terminals.Row_Access := Terminals.Get (C, Nt);
      O              : constant Objects.Row_Access := Objects.Get (C, No);
      X              : Wire_End_Row;
      At_Row         : U32;
   begin
      for I in 0 .. Last (Nw) loop
         if W (I).Source /= None and then not In_Run (W (I).Source, W (I).Ends_First, W (I).Ends_Count) then
            Fail (C, T_Wire, U32 (I), "source " & Img (U64 (W (I).Source)) & " is not one of its ends");
         end if;
         for K in 0 .. Last (W (I).Ends_Count) loop
            At_Row := W (I).Ends_First + U32 (K);
            X := E (Row_Index (At_Row));
            if X.Wire /= U32 (I) then
               Fail (C, T_Wire_End, At_Row, "names wire " & Img (U64 (X.Wire)) & " in the run of wire " & Img (U64 (I)));
            end if;
            if X.Object /= None and then O (Row_Index (X.Object)).Oid /= X.Oid then
               Fail (C, T_Wire_End, At_Row, "object " & Img (U64 (X.Object)) & " has oid "
                     & Img (U64 (O (Row_Index (X.Object)).Oid)) & ", not " & Img (U64 (X.Oid)));
            end if;
            if X.Terminal /= None then
               if T (Row_Index (X.Terminal)).Node = None then
                  Fail (C, T_Wire_End, At_Row, "terminal " & Img (U64 (X.Terminal)) & " belongs to no node");
               end if;
               if T (Row_Index (X.Terminal)).Object /= X.Object then
                  Fail (C, T_Wire_End, At_Row, "terminal " & Img (U64 (X.Terminal)) & " is object "
                        & Img (U64 (T (Row_Index (X.Terminal)).Object)) & ", the end names " & Img (U64 (X.Object)));
               end if;
            end if;
         end loop;
      end loop;
   end Wire_Ends_Owned;

   procedure Wire_Segments_Placed (C : in out Context) is
      Nw, Ne, Ns : U32;
      W          : constant Wires.Row_Access := Wires.Get (C, Nw);
      E          : constant Wire_Ends.Row_Access := Wire_Ends.Get (C, Ne);
      G          : constant Segments.Row_Access := Segments.Get (C, Ns);
      S          : Wire_Segment_Row;
      X          : Wire_End_Row;
   begin
      for I in 0 .. Last (Nw) loop
         if (W (I).Fidelity = Route_None and then W (I).Segments_Count /= 0)
           or else (W (I).Fidelity = Route_Stub and then W (I).Segments_Count = 0)
         then
            Fail (C, T_Wire, U32 (I), "fidelity " & Img (U64 (W (I).Fidelity)) & " with "
                  & Img (U64 (W (I).Segments_Count)) & " segments");
         end if;
         for K in 0 .. Last (W (I).Segments_Count) loop
            S := G (Row_Index (W (I).Segments_First) + K);
            if S.From_X /= S.To_X and then S.From_Y /= S.To_Y then
               Fail (C, T_Wire_Segment, W (I).Segments_First + U32 (K), "runs from " & Img (S.From_X) & "," & Img (S.From_Y)
                     & " to " & Img (S.To_X) & "," & Img (S.To_Y));
            end if;
         end loop;
         for K in 0 .. Last (W (I).Ends_Count) loop
            X := E (Row_Index (W (I).Ends_First) + K);
            if X.Placed /= End_None and then X.Segment = None then
               Fail (C, T_Wire_End, W (I).Ends_First + U32 (K), "placed " & Img (U64 (X.Placed)) & " with no segment");
            end if;
            if X.Segment /= None
              and then (not In_Run (X.Segment, W (I).Segments_First, W (I).Segments_Count) or else X.Segment_Point > 1)
            then
               Fail (C, T_Wire_End, W (I).Ends_First + U32 (K), "segment " & Img (U64 (X.Segment)) & " point "
                     & Img (U64 (X.Segment_Point)) & " outside its wire's run");
            end if;
         end loop;
      end loop;
   end Wire_Segments_Placed;

   procedure Wire_Fidelities (C : in out Context) is
      Nw : U32;
      W  : constant Wires.Row_Access := Wires.Get (C, Nw);
   begin
      for I in 0 .. Last (Nw) loop
         Tally (C, U64 (W (I).Fidelity));
      end loop;
   end Wire_Fidelities;

   procedure Wire_End_Placements (C : in out Context) is
      Ne : U32;
      E  : constant Wire_Ends.Row_Access := Wire_Ends.Get (C, Ne);
   begin
      for I in 0 .. Last (Ne) loop
         Tally (C, U64 (E (I).Placed));
      end loop;
   end Wire_End_Placements;

   procedure Wire_Type_Codes (C : in out Context) is
      Nw : U32;
      W  : constant Wires.Row_Access := Wires.Get (C, Nw);
   begin
      for I in 0 .. Last (Nw) loop
         if (W (I).Known and Wire_Type_Known) /= 0 then
            Tally (C, U64 (W (I).Type_Code));
         end if;
      end loop;
   end Wire_Type_Codes;

   procedure Wire_Depth_In_Range (C : in out Context) is
      Nw : U32;
      W  : constant Wires.Row_Access := Wires.Get (C, Nw);
   begin
      for I in 0 .. Last (Nw) loop
         if (W (I).Known and Wire_Type_Known) /= 0
           and then (W (I).Depth < Min_Wire_Depth or else W (I).Depth > Max_Wire_Depth)
         then
            Fail (C, T_Wire, U32 (I), "depth " & Img (U64 (W (I).Depth)));
         end if;
      end loop;
   end Wire_Depth_In_Range;

   procedure Basic_Snippet_Routes (C : in out Context) is
      Path : constant String := To_String (C.Path);
      Ns   : U32;
      G    : Segments.Row_Access;
      S    : Wire_Segment_Row;
      Want : Run;
   begin
      if Path'Length < Basic_Snippet'Length or else Path (Path'Last - Basic_Snippet'Length + 1 .. Path'Last) /= Basic_Snippet
      then
         return;
      end if;
      Tally (C, 0);
      G := Segments.Get (C, Ns);
      if Ns /= Basic_Segments'Length then
         Fail (C, T_Wire_Segment, None, Img (U64 (Ns)) & " segments, not " & Img (U64 (Basic_Segments'Length)));
      end if;
      for I in 0 .. Natural'Min (Natural (Ns), Basic_Segments'Length) - 1 loop
         S := G (Row_Index (I));
         Want := Basic_Segments (I);
         if S.From_X /= Want.From_X or else S.From_Y /= Want.From_Y or else S.To_X /= Want.To_X
           or else S.To_Y /= Want.To_Y
         then
            Fail (C, T_Wire_Segment, U32 (I), "runs " & Img (S.From_X) & "," & Img (S.From_Y) & " to " & Img (S.To_X)
                  & "," & Img (S.To_Y) & ", not " & Img (Want.From_X) & "," & Img (Want.From_Y) & " to "
                  & Img (Want.To_X) & "," & Img (Want.To_Y));
         end if;
      end loop;
   end Basic_Snippet_Routes;

   procedure Basic_Snippet_Routes_Finish (C : in out Context) is
   begin
      if Pinned_Run and then States (C.Law).Tallies.Is_Empty then
         Fail (C, T_Wire_Segment, None, "the corpus has no file ending " & Basic_Snippet);
      end if;
      States (C.Law).Tallies.Clear;
   end Basic_Snippet_Routes_Finish;

   function Wire_Laws return Law_List is
     [(Name => S ("wire_ends_owned"),
       Statement => S ("every wire end names its wire, an object of its oid and a terminal of a node on that object, and a wire's source is one of its ends"),
       Needs => Tables ([T_Wire, T_Wire_End, T_Terminal, T_Object]), Check => Wire_Ends_Owned'Access, others => <>),
      (Name => S ("wire_segments_placed"),
       Statement => S ("a wire with no route has no segments and a stubbed wire has some, every segment is horizontal or vertical, and an end's drawn point is a segment of its own wire, which every placed end has"),
       Needs => Tables ([T_Wire, T_Wire_End, T_Wire_Segment]), Check => Wire_Segments_Placed'Access, others => <>),
      (Name => S ("wire_fidelities"), Statement => S ("the number of wires of each route fidelity equals the pinned table"),
       Needs => Tables ([T_Wire]), Check => Wire_Fidelities'Access, Key => Enum_Key, Key_Enum => S ("lw_route_fidelity"),
       Pins => S ("route_none=23033;route_walked=176357;route_closed=277971;route_stub=3900"), others => <>),
      (Name => S ("wire_end_placements"),
       Statement => S ("the number of wire ends of each placement equals the pinned table"), Needs => Tables ([T_Wire_End]),
       Check => Wire_End_Placements'Access, Key => Enum_Key, Key_Enum => S ("lw_end_placement"),
       Pins => S ("end_none=99522;end_route=726600;end_face=142096;end_centre=32445;end_closing=2645" &
                  ";end_stub_straight=8954;end_stub_bent=1624"), others => <>),
      (Name => S ("wire_type_codes"),
       Statement => S ("the number of wires recording each type code equals the pinned table"), Needs => Tables ([T_Wire]),
       Check => Wire_Type_Codes'Access, Key => Hex_Key,
       Pins => S ("0x0=23;0x1=219;0x2=10467;0x3=39714;0x4=592;0x5=4647;0x6=10393;0x7=14978;0x8=3643;0x9=493" &
                  ";0xa=12419;0xb=312;0xc=16;0xd=118;0xe=3;0x21=43673;0x30=93536;0x32=15390;0x33=931;0x37=1844" &
                  ";0x50=138400;0x51=10326;0x53=4350;0x54=1438;0x5f=29;0x70=66142;0x71=6119;0x73=59;0x74=262" &
                  ";0xff=703"), others => <>),
      (Name => S ("wire_depth_in_range"),
       Statement => S ("every wire that records its type code records a depth from 1 to 6"), Needs => Tables ([T_Wire]),
       Check => Wire_Depth_In_Range'Access, Expect_Documents => 2, Expect_Violations => 2,
       Reason => S ("two DCAF editor VIs each carry a wire whose lastSignalKind gives depth 7"), others => <>),
      (Name => S ("basic_snippet_routes"),
       Statement => S ("the wires of the snippet basic.png run along the segments pinned for it"),
       Needs => Tables ([T_Wire_Segment]), Check => Basic_Snippet_Routes'Access,
       Finish => Basic_Snippet_Routes_Finish'Access, others => <>)];

   procedure Node_Kinds_Link (C : in out Context) is
      Nn, Ns, Nk, Nc, Nt : U32;
      D                  : constant Nodes.Row_Access := Nodes.Get (C, Nn);
      S                  : constant Structures.Row_Access := Structures.Get (C, Ns);
      K                  : constant Constants.Row_Access := Constants.Get (C, Nk);
      Ctl                : constant Controls.Row_Access := Controls.Get (C, Nc);
      T                  : constant Terminals.Row_Access := Terminals.Get (C, Nt);
      W                  : U32;
      N                  : U32;
   begin
      for I in 0 .. Last (Nn) loop
         W := D (I).What;
         case D (I).Kind is
            when Node_Structure =>
               if W >= Ns or else S (Row_Index (W)).Object /= D (I).Object then
                  Fail (C, T_Node, U32 (I), "structure " & Img (U64 (W)) & " is not its object");
               end if;
            when Node_Constant =>
               if W >= Nk or else K (Row_Index (W)).Object /= D (I).Object then
                  Fail (C, T_Node, U32 (I), "constant " & Img (U64 (W)) & " is not its object");
               end if;
            when Node_Panel_Terminal =>
               if W /= None and then (W >= Nc or else Ctl (Row_Index (W)).Diagram_Terminal /= U32 (I)) then
                  Fail (C, T_Node, U32 (I), "control " & Img (U64 (W)) & " does not name it back");
               end if;
            when Node_Border =>
               if W = None then
                  for J in 0 .. Last (Nt) loop
                     if T (J).Border = D (I).Object then
                        Fail (C, T_Node, U32 (I), "a border node that names no terminal, though terminal "
                              & Img (U64 (J)) & " lies on it");
                        exit;
                     end if;
                  end loop;
               elsif W >= Nt or else T (Row_Index (W)).Border = None then
                  Fail (C, T_Node, U32 (I), "terminal " & Img (U64 (W)) & " is on no border");
               end if;
            when others =>
               null;
         end case;
      end loop;
      for I in 0 .. Last (Nc) loop
         N := Ctl (I).Diagram_Terminal;
         if N /= None and then (D (Row_Index (N)).Kind /= Node_Panel_Terminal or else D (Row_Index (N)).What /= U32 (I))
         then
            Fail (C, T_Control, U32 (I), "node " & Img (U64 (N)) & " does not name it back");
         end if;
      end loop;
   end Node_Kinds_Link;

   function Node_Laws return Law_List is
     [(Name => S ("node_terminals_owned"),
       Statement => S ("the terminals are the nodes' runs back to back, each naming its node and its place"),
       Needs => Tables ([T_Node, T_Terminal]), Check => Node_Terminals_Owned'Access, others => <>),
      (Name => S ("node_kinds_link"),
       Statement => S ("a structure, constant or panel terminal names the row it stands for, a border node names a terminal on a border or, when no terminal lies on it, none, and a control's diagram terminal names it back"),
       Needs => Tables ([T_Node, T_Structure, T_Constant, T_Control, T_Terminal]), Check => Node_Kinds_Link'Access,
       others => <>),
      (Name => S ("node_kinds"), Statement => S ("the number of nodes of each kind equals the pinned table"),
       Needs => Tables ([T_Node]), Check => Node_Kinds'Access, Key => Enum_Key, Key_Enum => S ("lw_node_kind"),
       Pins => S ("node_other=44510;node_primitive=53515;node_sub_vi=52138;node_structure=29015" &
                  ";node_constant=62272;node_foreign_call=1233;node_panel_terminal=50505;node_border=2194" &
                  ";node_xnode=133"), others => <>),
      (Name => S ("terminal_roles"), Statement => S ("the number of terminals of each role equals the pinned table"),
       Needs => Tables ([T_Terminal]), Check => Terminal_Roles'Access, Key => Enum_Key,
       Key_Enum => S ("lw_terminal_role"),
       Pins => S ("terminal_plain=1091193;terminal_tunnel=437255;terminal_shift_left=15474" &
                  ";terminal_shift_right=15362;terminal_iteration=8024;terminal_count=11972" &
                  ";terminal_loop_condition=2708;terminal_tunnel_condition=1392;terminal_selector=59529" &
                  ";terminal_sequence_tunnel=11911;terminal_frame_tunnel=2752;terminal_in_place_array=652" &
                  ";terminal_in_place_index=198;terminal_in_place_element=954"), others => <>)];

end Node_Laws;
