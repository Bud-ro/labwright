with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Geometry;    use Lw.Geometry;
with Lw.Attach;      use Lw.Attach;
with Lw.Route;       use Lw.Route;
with Lw.Wire_Build;

package body Lw.Place is

   Exact_Max : constant := 16;
   Container_Min : constant := 17;
   Three_Points : constant := 3;
   Four_Points : constant := 4;
   Max_Run : constant := 1024;

   subtype Run_Slot is Big range 0 .. Max_Run - 1;
   subtype Run_Count is Big range 0 .. Max_Run;

   type Point_Run is array (Run_Slot) of Point;
   type Shape_Run is array (Run_Slot) of U16;
   type Start_Run is array (Run_Slot) of Run_Count;

   type Maybe_Int is record
      Known : Boolean;
      V     : I32;
   end record;

   No_Int : constant Maybe_Int := (False, 0);

   type Tip is record
      End_At  : Big;
      Placed  : Placement;
      Behind  : Boolean;
      Heading : Maybe_Point;
   end record;

   type Tip_Pair is array (Big range 0 .. 1) of Tip;

   type Placer is record
      Pts      : Point_Run;
      N_Pts    : Run_Count;
      Legs     : Point_Run;
      Shapes   : Shape_Run;
      N_Legs   : Run_Count;
      Starts   : Start_Run;
      N_Starts : Run_Count;
      Tips     : Tip_Pair;
   end record;

   function Blank_Placer return Placer is
     ((Pts => [others => (0, 0)], N_Pts => 0, Legs => [others => (0, 0)], Shapes => [others => 0], N_Legs => 0,
       Starts => [others => 0], N_Starts => 0,
       Tips => [others => (End_At => 0, Placed => Route_Placed, Behind => False, Heading => No_Point)]));

   procedure Tips_At (P : in out Placer; First : Big; Last : Big; Placed : Placement) is
   begin
      P.Tips := [(End_At => First, Placed => Placed, Behind => False, Heading => No_Point),
                 (End_At => Last, Placed => Placed, Behind => False, Heading => No_Point)];
   end Tips_At;

   procedure Start_Leg (P : in out Placer) is
   begin
      if P.N_Starts < Max_Run then
         P.Starts (P.N_Starts) := P.N_Legs;
         P.N_Starts := P.N_Starts + 1;
      end if;
   end Start_Leg;

   procedure Push_Leg (P : in out Placer; Q : Point; Shape : U16) is
   begin
      if P.N_Legs < Max_Run then
         P.Legs (P.N_Legs) := Q;
         P.Shapes (P.N_Legs) := Shape;
         P.N_Legs := P.N_Legs + 1;
      end if;
   end Push_Leg;

   procedure Leg_Two (P : in out Placer; A : Point; B : Point) is
   begin
      Start_Leg (P);
      Push_Leg (P, A, 0);
      Push_Leg (P, B, 0);
   end Leg_Two;

   procedure Leg_Three (P : in out Placer; A : Point; B : Point; C : Point) is
   begin
      Start_Leg (P);
      Push_Leg (P, A, 0);
      Push_Leg (P, B, 0);
      Push_Leg (P, C, 0);
   end Leg_Three;

   procedure Leg_Points (P : in out Placer) is
      Q : Point;
   begin
      Start_Leg (P);
      for K in 0 .. P.N_Pts - 1 loop
         Q := P.Pts (K);
         Push_Leg (P, Q, 0);
      end loop;
   end Leg_Points;

   procedure Push_Pt (P : in out Placer; Q : Point) is
   begin
      if P.N_Pts < Max_Run then
         P.Pts (P.N_Pts) := Q;
         P.N_Pts := P.N_Pts + 1;
      end if;
   end Push_Pt;

   function Node_Slot (V : U32) return Length is (Big (V));

   function Tail_Of (Swapped : Boolean) return Big is (if Swapped then 1 else 0);

   function Head_Of (Swapped : Boolean) return Big is (if Swapped then 0 else 1);

   function Holds (R : Rect; P : Point) return Boolean is
     (P.X >= R.Left and then P.X < R.Right and then P.Y >= R.Top and then P.Y < R.Bottom);

   function Floor_Half (V : I32) return I32 is (I32 ((Big (V) - Big (V) mod 2) / 2));

   function Centre (R : Rect) return Point is
     ((X => Floor_Half (Add (R.Left, R.Right)), Y => Floor_Half (Add (R.Top, R.Bottom))));

   function Midpoint (R : Rect) return Point is
     ((X => Add (R.Left, Half (Sub (R.Right, R.Left))), Y => Add (R.Top, Half (Sub (R.Bottom, R.Top)))));

   function Travel (From : Point; To : Point) return Point is
     ((X => Sign_Of (Sub (To.X, From.X)), Y => Sign_Of (Sub (To.Y, From.Y))));

   function Axis_Step (Horizontal : Boolean; S : I32) return Point is
     (if Horizontal then (X => S, Y => 0) else (X => 0, Y => S));

   function Corner_Rect (L, T, R, B : I32) return Rect is ((Left => L, Top => T, Right => R, Bottom => B));

   function Anchor_Of (E : Wire_End_Row) return Maybe_Rect is
     (if (E.Has and Bit (Has_Anchor)) /= 0
      then Known_Rect (Corner_Rect (E.Anchor_Left, E.Anchor_Top, E.Anchor_Right, E.Anchor_Bottom))
      else No_Rect);

   function Meets_Of (E : Wire_End_Row) return Maybe_Rect is
     (if (E.Has and Bit (Has_Meets)) /= 0
      then Known_Rect (Corner_Rect (E.Meets_Left, E.Meets_Top, E.Meets_Right, E.Meets_Bottom))
      else No_Rect);

   function Closing_Sign (R : Two) return I32 is
     (if R.N_Signs = 0 then Dx (R.Dir) + Dy (R.Dir) else R.Signs (R.N_Signs - 1));

   procedure Finish
     (Records : Record_Array; Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Attach_Of : U32_Array;
      Predates : Boolean; Cover_L, Icon_L, Furn_L, Shell_L : Heap_Item_Array; N : Counts; Paths : Path_Array;
      Nodes : Path_Node_Array; Wires : in out Wire_Row_Array; Ends : in out Wire_End_Row_Array;
      Segs : in out Wire_Segment_Row_Array; Made : out Length; Ok : out Boolean)
   is
      Seg : Segments := [others => (0, 0)];

      function Ctx return Boolean is
        (Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
         and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length and then Cover_L'First = 0
         and then Icon_L'First = 0 and then Furn_L'First = 0 and then Shell_L'First = 0
         and then Seg (Cover).Stop <= Cover_L'Length and then Seg (Icons).Stop <= Icon_L'Length
         and then Seg (Furniture).Stop <= Furn_L'Length and then Seg (Shells).Stop <= Shell_L'Length
         and then Ends'First = 0 and then Nodes'First = 0 and then Records'First = 0);

      function Obj (Raw : U32) return Maybe_Row is
        (if Raw /= None and then Big (Raw) < Objects'Length then Big (Raw) else No_Row)
      with
        Pre  => Objects'First = 0,
        Post => Obj'Result < Objects'Length;

      function Icon (R : Maybe_Rect) return Boolean is (Is_Icon (Icon_L, Seg (Icons), R))
      with Pre => Ctx;

      function End_At (W : Wire_Row; I : Big) return Wire_End_Row is
        (if Big (W.Ends_First) + I < Ends'Length and then I >= 0 then Ends (Big (W.Ends_First) + I)
         else (Wire => 0, Terminal => None, Object => None, Oid => 0, Type_Of => None, Has => 0, Anchor_Left => 0,
               Anchor_Top => 0, Anchor_Right => 0, Anchor_Bottom => 0, Meets_Left => 0, Meets_Top => 0,
               Meets_Right => 0, Meets_Bottom => 0, Segment => None, Segment_Point => 0, Placed => 0,
               Heading_X => 0, Heading_Y => 0))
      with Pre => Ctx;

      function Owner (Raw : U32) return Maybe_Row is
        (if Obj (Raw) = No_Row then No_Row else Parent_Of (Objects, Obj (Raw)))
      with
        Pre  => Ctx,
        Post => Owner'Result < Objects'Length;

      function Ink_Edge (Object : Maybe_Row; Horizontal : Boolean; Cross : I32; S : I32) return Maybe_Int with
        Pre => Ctx and then Object < Objects'Length
      is
         B : Maybe_Rect;
      begin
         if Object = No_Row or else not Lw.Place_Heap.Icon_Key_Known (Objects, Facts, Object) then
            return No_Int;
         end if;
         B := Bounds_Of (Objects, Object);
         if not B.Known then
            return No_Int;
         end if;
         if Horizontal then
            if Cross < B.Box.Top or else Cross >= B.Box.Bottom then
               return No_Int;
            end if;
            return (True, (if S >= 0 then B.Box.Left else B.Box.Right));
         end if;
         if Cross < B.Box.Left or else Cross >= B.Box.Right then
            return No_Int;
         end if;
         return (True, (if S >= 0 then B.Box.Top else B.Box.Bottom));
      end Ink_Edge;

      function Wire_Attach_Point (E : Maybe_Row) return Maybe_Point is
        (if E = No_Row then No_Point
         else Point_From (Objects, Attach_Of, Predates, Attach_Rect (Pool, Objects, Facts, Attach_Of, Predates, E), E))
      with Pre => Ctx and then E < Objects'Length;

      function Terminal_Point (E : Maybe_Row; Box : Maybe_Rect) return Partial with
        Pre => Ctx and then E < Objects'Length
      is
         Q     : Maybe_Point := Wire_Attach_Point (E);
         Child : Dco_Child;
      begin
         if not Q.Known then
            Child := Dco_Child_Of (Objects, Facts, Predates, E);
            if not Child.Known then
               return (False, False, False, 0, 0);
            end if;
            Q := Known_Point (Child.Centre);
         end if;
         if Box.Known and then not Holds (Box.Box, Q.P) then
            return (False, False, False, 0, 0);
         end if;
         return (Known => True, Has_X => True, Has_Y => True, X => Q.P.X, Y => Q.P.Y);
      end Terminal_Point;

      procedure Shift_All (P : in out Placer; D : Point; Stop : Big) is
      begin
         for K in 0 .. Big'Min (Stop, P.N_Pts) - 1 loop
            P.Pts (K) := (X => Add (P.Pts (K).X, D.X), Y => Add (P.Pts (K).Y, D.Y));
         end loop;
      end Shift_All;

      procedure Slide_Slack_Head (P : in out Placer; W : Wire_Row; Slack : Point) with
        Pre => Ctx and then P.N_Pts >= 1
      is
         E        : constant Maybe_Row := Obj (End_At (W, 0).Object);
         T        : Partial := Primitive_Terminal (Objects, Facts, E);
         Head     : constant Point := P.Pts (0);
         Slide    : Maybe_Int := No_Int;
         Resolved : Boolean;
      begin
         if not T.Known then
            T := Terminal_Point (E, Anchor_Of (End_At (W, 0)));
         end if;
         if Slack.X /= 0 then
            if T.Known and then T.Has_X then
               Slide := (True, Sub (T.X, Head.X));
            end if;
         elsif T.Known and then T.Has_Y then
            Slide := (True, Sub (T.Y, Head.Y));
         end if;
         Resolved := T.Known and then T.Has_X and then T.Has_Y and then Slide.Known
           and then Signed (Slide.V, Sign_Of (Add (Slack.X, Slack.Y))) >= 0
           and then (if Slack.X /= 0 then Head.Y = T.Y else Head.X = T.X);
         if not Resolved then
            P.N_Pts := 0;
            return;
         end if;
         Shift_All (P, (if Slack.X /= 0 then (X => Slide.V, Y => 0) else (X => 0, Y => Slide.V)), P.N_Pts - 1);
      end Slide_Slack_Head;

      procedure Reanchor (P : in out Placer; W : Wire_Row) with
        Pre => Ctx and then P.N_Pts >= 1
      is
         Shift    : Maybe_Point := No_Point;
         Conflict : Boolean := False;
         E        : Maybe_Row;
         Child    : Dco_Child;
         T        : Maybe_Point;
         D        : Point;
         At_Pt    : Point;
         Source   : Maybe_Rect;
         Mid      : Point;
         Head     : Point;
      begin
         if W.Ends_Count = 2 then
            for I in Big range 0 .. 1 loop
               At_Pt := (if I = 0 then P.Pts (0) else P.Pts (P.N_Pts - 1));
               E := Obj (End_At (W, I).Object);
               if E /= No_Row and then not Wire_Attach_Point (E).Known then
                  Child := Dco_Child_Of (Objects, Facts, Predates, E);
                  if Child.Known and then Child.Centre = At_Pt then
                     T := Primitive_Attach (Objects, Facts, E);
                     if T.Known then
                        D := (X => Sub (T.P.X, At_Pt.X), Y => Sub (T.P.Y, At_Pt.Y));
                        if D.X /= 0 or else D.Y /= 0 then
                           if Shift.Known then
                              if Shift.P /= D then
                                 Conflict := True;
                              end if;
                           else
                              Shift := Known_Point (D);
                           end if;
                        end if;
                     end if;
                  end if;
               end if;
            end loop;
         end if;
         if Conflict then
            P.N_Pts := 0;
         elsif Shift.Known then
            Shift_All (P, Shift.P, P.N_Pts);
         end if;
         Source := Anchor_Of (End_At (W, 0));
         if P.N_Pts >= 2 and then Icon (Source) then
            Mid := Centre (Source.Box);
            Head := P.Pts (0);
            P.Pts (0) := (if Head.Y = P.Pts (1).Y then (X => Mid.X, Y => Head.Y) else (X => Head.X, Y => Mid.Y));
            P.Tips (0).Placed := Lw.Wire_Work.Centre;
         end if;
      end Reanchor;

      procedure Extend_Into_Sink (P : in out Placer; W : Wire_Row; Pth : Path; Sink : Rect) with
        Pre => Ctx and then P.N_Pts >= 1
      is
         Far       : constant Maybe_Row := Obj (End_At (W, Big (W.Ends_Count) - 1).Object);
         Far_Obj   : constant Maybe_Row := (if Far = No_Row then No_Row else Bounded_Owner (Objects, Far));
         Last      : constant Point := P.Pts (P.N_Pts - 1);
         Horiz     : Boolean;
         Sgn       : I32;
         Face_At   : Maybe_Int;
         From      : I32;
         Ahead     : Boolean;
         At_V      : I32;
         Near      : I32;
         Mid       : Point;
         Prior     : Point;
         S         : I32;
         Edge      : Maybe_Int;
      begin
         if Pth.Closing.Known then
            Horiz := Pth.Closing.P.X /= 0;
            Sgn := Add (Pth.Closing.P.X, Pth.Closing.P.Y);
            Face_At := Ink_Edge (Far_Obj, Horiz, (if Horiz then Last.Y else Last.X), Sgn);
            From := (if Horiz then Last.X else Last.Y);
            Ahead := Face_At.Known and then Signed (Sub (Face_At.V, From), Sign_Of (Sgn)) > 0;
            At_V := (if Ahead then Face_At.V else Add (From, Sgn));
            Push_Pt (P, (if Horiz then (X => At_V, Y => Last.Y) else (X => Last.X, Y => At_V)));
            P.Tips (1).Placed := (if Ahead then Face else Closing);
            if not Ahead then
               Near := (if Horiz then (if Sgn > 0 then Sink.Left else Sink.Right)
                        else (if Sgn > 0 then Sink.Top else Sink.Bottom));
               P.Tips (1).Behind := Signed (Sub (Near, From), Sign_Of (Sgn)) <= 0;
            end if;
            return;
         end if;
         if P.N_Pts < 2 then
            return;
         end if;
         Mid := Centre (Sink);
         Prior := P.Pts (P.N_Pts - 2);
         if Last.Y = Prior.Y then
            S := (if Last.X >= Prior.X then 1 else -1);
            Edge := Ink_Edge (Far_Obj, True, Last.Y, S);
            At_V := (if Edge.Known then Edge.V else Mid.X);
            if At_V /= Prior.X then
               P.Pts (P.N_Pts - 1) := (X => At_V, Y => Last.Y);
               P.Tips (1).Placed := (if Edge.Known then Face else Lw.Wire_Work.Centre);
            end if;
         else
            S := (if Last.Y >= Prior.Y then 1 else -1);
            Edge := Ink_Edge (Far_Obj, False, Last.X, S);
            At_V := (if Edge.Known then Edge.V else Mid.Y);
            if At_V /= Prior.Y then
               P.Pts (P.N_Pts - 1) := (X => Last.X, Y => At_V);
               P.Tips (1).Placed := (if Edge.Known then Face else Lw.Wire_Work.Centre);
            end if;
         end if;
      end Extend_Into_Sink;

      procedure Trim_To_Furniture (P : in out Placer; W : Wire_Row; Head : Boolean) with
        Pre  => Ctx and then P.N_Pts >= 2,
        Post => P.N_Pts = P.N_Pts'Old
      is
         A      : constant Maybe_Rect := Anchor_Of (End_At (W, (if Head then 0 else Big (W.Ends_Count) - 1)));
         At_Pt  : constant Big := (if Head then 0 else P.N_Pts - 1);
         E      : constant Point := P.Pts (At_Pt);
         Next   : constant Point := (if Head then P.Pts (1) else P.Pts (P.N_Pts - 2));
         Horiz  : Boolean;
         S      : I32;
         Ea     : I32;
         Na     : I32;
         Best   : Maybe_Int := No_Int;
         F      : Rect;
         Near   : I32;
         Along  : I32;
         Limit  : I32;
      begin
         if not A.Known or else not Positive_Box (A.Box) or else Icon (A) then
            return;
         end if;
         if not Holds (A.Box, E) then
            return;
         end if;
         Horiz := E.Y = Next.Y;
         if not Horiz and then E.X /= Next.X then
            return;
         end if;
         S := (if Horiz then Sign_Of (Sub (Next.X, E.X)) else Sign_Of (Sub (Next.Y, E.Y)));
         if S = 0 then
            return;
         end if;
         Ea := (if Horiz then E.X else E.Y);
         Na := (if Horiz then Next.X else Next.Y);
         for K in Seg (Furniture).First .. Seg (Furniture).Stop - 1 loop
            F := Furn_L (K).Box;
            if not (F.Left < A.Box.Left or else F.Top < A.Box.Top or else F.Right > A.Box.Right
                    or else F.Bottom > A.Box.Bottom)
              and then not (if Horiz then E.Y < F.Top or else E.Y >= F.Bottom else E.X < F.Left or else E.X >= F.Right)
            then
               if Holds (F, E) then
                  return;
               end if;
               Near := (if Horiz then (if S > 0 then F.Left else Sub (F.Right, 1))
                        else (if S > 0 then F.Top else Sub (F.Bottom, 1)));
               Along := Signed (Sub (Near, Ea), S);
               Limit := Signed (Sub (Na, Ea), S);
               if not (Along <= 0 or else Along > Limit)
                 and then (not Best.Known or else Along < Signed (Sub (Best.V, Ea), S))
               then
                  Best := (True, Near);
               end if;
            end if;
         end loop;
         if not Best.Known then
            return;
         end if;
         P.Pts (At_Pt) := (if Horiz then (X => Best.V, Y => E.Y) else (X => E.X, Y => Best.V));
         P.Tips (if Head then 0 else 1).Placed := Face;
      end Trim_To_Furniture;

      function Covered (A : Point; B : Point) return Boolean with
        Pre => Ctx
      is
         Horiz      : constant Boolean := A.Y = B.Y;
         Lo         : constant I32 := (if Horiz then I32'Min (A.X, B.X) else I32'Min (A.Y, B.Y));
         Hi         : constant I32 := (if Horiz then I32'Max (A.X, B.X) else I32'Max (A.Y, B.Y));
         At_V       : I32 := Lo;
         Progressed : Boolean := True;
         Box        : Rect;
         Box_Lo     : I32;
         Box_Hi     : I32;
      begin
         while At_V <= Hi and then Progressed loop
            pragma Loop_Variant (Increases => At_V);
            Progressed := False;
            for K in Seg (Cover).First .. Seg (Cover).Stop - 1 loop
               pragma Loop_Invariant (At_V >= At_V'Loop_Entry and then (if Progressed then At_V > At_V'Loop_Entry));
               Box := Cover_L (K).Box;
               if (if Horiz then A.Y >= Box.Top and then A.Y < Box.Bottom else A.X >= Box.Left and then A.X < Box.Right)
               then
                  Box_Lo := (if Horiz then Box.Left else Box.Top);
                  Box_Hi := (if Horiz then Box.Right else Box.Bottom);
                  if Box_Lo <= Add (At_V, 1) and then Box_Hi > At_V then
                     At_V := Box_Hi;
                     Progressed := True;
                  end if;
               end if;
            end loop;
            exit when not Progressed;
         end loop;
         return At_V > Hi;
      end Covered;

      function Under_Nodes (P : Placer) return Boolean with
        Pre => Ctx
      is
      begin
         for K in 1 .. P.N_Pts - 1 loop
            if not Covered (P.Pts (K - 1), P.Pts (K)) then
               return False;
            end if;
         end loop;
         return P.N_Pts /= 0;
      end Under_Nodes;

      function Under_Sink (P : Placer; W : Wire_Row) return Boolean with
        Pre => Ctx and then P.N_Pts >= 1
      is
         Sink   : constant Maybe_Rect := Anchor_Of (End_At (W, Big (W.Ends_Count) - 1));
         Last   : constant Point := P.Pts (P.N_Pts - 1);
         Inside : Placer;
      begin
         if W.Ends_Count < 2 or else not Icon (Sink) then
            return Under_Nodes (P);
         end if;
         Inside := P;
         Inside.Pts (P.N_Pts - 1) :=
           (X => (if Last.X = Sink.Box.Right then Sub (Sink.Box.Right, 1) else Last.X),
            Y => (if Last.Y = Sink.Box.Bottom then Sub (Sink.Box.Bottom, 1) else Last.Y));
         return Under_Nodes (Inside);
      end Under_Sink;

      type Bound is record
         Known : Boolean;
         At_V  : I32;
         Icon  : Boolean;
      end record;

      function Visible_Bound (W : Wire_Row; I : Big; Horiz : Boolean; Cross : I32; Low_Side : Boolean) return Bound
      with
        Pre => Ctx
      is
         M    : constant Maybe_Rect := Meets_Of (End_At (W, I));
         O    : constant Maybe_Row := Owner (End_At (W, I).Object);
         Edge : Maybe_Int;
         B    : Maybe_Rect;
      begin
         if M.Known and then Positive_Box (M.Box) then
            return (True, (if Horiz then (if Low_Side then M.Box.Right else Sub (M.Box.Left, 1))
                           else (if Low_Side then M.Box.Bottom else Sub (M.Box.Top, 1))), False);
         end if;
         if O = No_Row then
            return (False, 0, False);
         end if;
         Edge := Ink_Edge (O, Horiz, Cross, (if Low_Side then -1 else 1));
         if Edge.Known then
            return (True, (if Low_Side then Edge.V else Sub (Edge.V, 1)), True);
         end if;
         B := Bounds_Of (Objects, O);
         if not B.Known then
            return (False, 0, False);
         end if;
         if not (if Horiz then Cross >= B.Box.Top and then Cross < B.Box.Bottom
                 else Cross >= B.Box.Left and then Cross < B.Box.Right)
         then
            return (False, 0, False);
         end if;
         return (True, (if Horiz then (if Low_Side then B.Box.Right else Sub (B.Box.Left, 1))
                        else (if Low_Side then B.Box.Bottom else Sub (B.Box.Top, 1))), False);
      end Visible_Bound;

      procedure Straight_Stub (P : in out Placer; W : Wire_Row; R : Two) with
        Pre => Ctx
      is
         Horiz    : Boolean;
         Cross    : Maybe_Int := No_Int;
         Distinct : Natural := 0;
         V        : Maybe_Int;
         M        : Maybe_Rect;
         T        : Partial;
         Low_End  : Big;
         Lo, Hi   : Bound;
         Along    : Point;
      begin
         if not R.Has_Dir or else R.Points /= 2 or else W.Ends_Count /= 2 then
            return;
         end if;
         Horiz := Dy (R.Dir) = 0;
         for I in Big range 0 .. 1 loop
            V := No_Int;
            M := Meets_Of (End_At (W, I));
            if M.Known and then Positive_Box (M.Box) then
               V := (True, (if Horiz then Add (M.Box.Top, Half (Sub (M.Box.Bottom, M.Box.Top)))
                            else Add (M.Box.Left, Half (Sub (M.Box.Right, M.Box.Left)))));
            end if;
            if not V.Known then
               T := Primitive_Terminal (Objects, Facts, Obj (End_At (W, I).Object));
               if T.Known then
                  if Horiz and then T.Has_Y then
                     V := (True, T.Y);
                  elsif not Horiz and then T.Has_X then
                     V := (True, T.X);
                  end if;
               end if;
            end if;
            if V.Known then
               if not Cross.Known then
                  Cross := V;
                  Distinct := 1;
               elsif Cross.V /= V.V then
                  Distinct := 2;
               end if;
            end if;
         end loop;
         if Distinct /= 1 then
            return;
         end if;
         Low_End := (if Dx (R.Dir) > 0 or else Dy (R.Dir) > 0 then 0 else 1);
         Lo := Visible_Bound (W, Low_End, Horiz, Cross.V, True);
         if not Lo.Known then
            return;
         end if;
         Hi := Visible_Bound (W, 1 - Low_End, Horiz, Cross.V, False);
         if not Hi.Known then
            return;
         end if;
         if Lo.At_V > Hi.At_V and then not (Lo.Icon or else Hi.Icon) then
            return;
         end if;
         Tips_At (P, Low_End, 1 - Low_End, Stub_Straight);
         Along := (X => Dx (R.Dir), Y => Dy (R.Dir));
         for K in P.Tips'Range loop
            P.Tips (K).Heading := Known_Point (if P.Tips (K).End_At = 1 then Along else (X => -Along.X, Y => -Along.Y));
         end loop;
         if Horiz then
            Leg_Two (P, (Lo.At_V, Cross.V), (Hi.At_V, Cross.V));
         else
            Leg_Two (P, (Cross.V, Lo.At_V), (Cross.V, Hi.At_V));
         end if;
      end Straight_Stub;

      procedure Three_Point_Pair
        (P : in out Placer; W : Wire_Row; R : Two; Tail : Big; Head : Big; Done : out Boolean)
      with
        Pre => Ctx and then R.Has_Dir
      is
         A          : constant Maybe_Rect := Meets_Of (End_At (W, Tail));
         He         : Maybe_Row;
         Terminal   : Partial;
         Head_Owner : Maybe_Row;
         Closing    : I32;
         Head_Box   : Maybe_Rect;
         Start      : Point;
         Bend       : Point;
         Len0       : I32;
         Ch         : Boolean;
         Arrival    : I32;
         Catalogued : Maybe_Int := No_Int;
         Vis        : Point;
         Edge       : Maybe_Int;
         Far        : I32;
         Prim       : Maybe_Int := No_Int;
         Cc         : I32;
         Attach_C   : I32;
         To_Attach  : I32;
         Near       : I32;
         Vert       : Boolean;
      begin
         Done := False;
         if not A.Known or else not Positive_Box (A.Box) or else Meets_Of (End_At (W, Head)).Known then
            return;
         end if;
         Done := True;
         He := Obj (End_At (W, Head).Object);
         Terminal := Primitive_Terminal (Objects, Facts, He);
         Head_Owner := Owner (End_At (W, Head).Object);
         Closing := Closing_Sign (R);
         if Head_Owner = No_Row then
            return;
         end if;
         Head_Box := Bounds_Of (Objects, Head_Owner);
         if not Head_Box.Known then
            return;
         end if;
         Len0 := R.Lengths (0);
         Start := Midpoint (A.Box);
         Bend := (X => Add (Start.X, Signed (Len0, Dx (R.Dir))), Y => Add (Start.Y, Signed (Len0, Dy (R.Dir))));
         Ch := Dx (R.Dir) = 0;
         Vert := Dx (R.Dir) = 0;
         Arrival := (if Ch then Bend.Y else Bend.X);
         if Terminal.Known then
            if Ch and then Terminal.Has_Y then
               Catalogued := (True, Terminal.Y);
            elsif not Ch and then Terminal.Has_X then
               Catalogued := (True, Terminal.X);
            end if;
         end if;
         Vis := (X => (if Dx (R.Dir) = 0 then Start.X elsif Dx (R.Dir) > 0 then A.Box.Right else Sub (A.Box.Left, 1)),
                 Y => (if Dy (R.Dir) = 0 then Start.Y elsif Dy (R.Dir) > 0 then A.Box.Bottom else Sub (A.Box.Top, 1)));
         if Catalogued.Known and then Catalogued.V = Arrival then
            Edge := Ink_Edge (Head_Owner, Ch, Arrival, Closing);
            if not Edge.Known then
               return;
            end if;
            Far := Sub (Edge.V, Closing);
            Tips_At (P, Tail, Head, Stub_Bent);
            P.Tips (1).Heading := Known_Point (Axis_Step (Ch, Closing));
            Leg_Three (P, Vis, Bend, (if Ch then (X => Far, Y => Bend.Y) else (X => Bend.X, Y => Far)));
            return;
         end if;
         if Terminal.Known then
            if Vert and then Terminal.Has_Y then
               Prim := (True, Terminal.Y);
            elsif not Vert and then Terminal.Has_X then
               Prim := (True, Terminal.X);
            end if;
         end if;
         if Prim.Known then
            Cc := Add (Prim.V, Signed (Len0, Dx (R.Dir) + Dy (R.Dir)));
            Attach_C := (if Vert then Start.Y else Start.X);
            To_Attach :=
              (if Vert then (if Start.X >= Head_Box.Box.Right then 1 elsif Start.X < Head_Box.Box.Left then -1 else 0)
               else (if Start.Y >= Head_Box.Box.Bottom then 1 elsif Start.Y < Head_Box.Box.Top then -1 else 0));
            if Cc = Attach_C and then Closing = To_Attach then
               Edge := Ink_Edge (Head_Owner, Vert, Cc, -Closing);
               if not Edge.Known then
                  return;
               end if;
               Near := (if Vert then (if Closing > 0 then Sub (A.Box.Left, 1) else A.Box.Right)
                        else (if Closing > 0 then Sub (A.Box.Top, 1) else A.Box.Bottom));
               Tips_At (P, Head, Tail, Stub_Bent);
               P.Tips (0).Heading := Known_Point (Axis_Step (Vert, -Closing));
               P.Tips (1).Heading := Known_Point (Axis_Step (Vert, Closing));
               if Vert then
                  Leg_Two (P, (Edge.V, Cc), (Near, Cc));
               else
                  Leg_Two (P, (Cc, Edge.V), (Cc, Near));
               end if;
               return;
            end if;
         end if;
         if not Terminal.Known and then Bend.X > Head_Box.Box.Left and then Bend.X < Head_Box.Box.Right
           and then Bend.Y > Head_Box.Box.Top and then Bend.Y < Head_Box.Box.Bottom
         then
            Tips_At (P, Tail, Head, Stub_Bent);
            Leg_Two (P, Vis, Bend);
         end if;
      end Three_Point_Pair;

      procedure Three_Point_Stub (P : in out Placer; W : Wire_Row; R : Two) with
        Pre => Ctx
      is
         Done : Boolean;
      begin
         if not R.Has_Dir or else R.Points /= Three_Points or else R.N_Lengths /= 1 or else W.Ends_Count /= 2 then
            return;
         end if;
         for Swapped in Boolean loop
            Three_Point_Pair (P, W, R, Tail_Of (Swapped), Head_Of (Swapped), Done);
            exit when Done;
         end loop;
      end Three_Point_Stub;

      procedure Covered_Pair
        (P : in out Placer; W : Wire_Row; R : Two; Tail : Big; Head : Big; B : in out Bends; Done : out Boolean)
      with
        Pre => Ctx
      is
         A        : constant Maybe_Rect := Meets_Of (End_At (W, Tail));
         Walked   : Boolean;
         Last     : Point;
         Ch       : Boolean;
         S        : I32;
         Arrival  : I32;
         T        : Partial;
         Ho       : Maybe_Row;
         Edge     : Maybe_Int;
         Terminus : I32;
         Border   : I32;
      begin
         Done := False;
         if not A.Known or else not Positive_Box (A.Box) or else Meets_Of (End_At (W, Head)).Known then
            return;
         end if;
         Done := True;
         Walk_Bends (R, Midpoint (A.Box), B, Walked);
         if not Walked then
            return;
         end if;
         for K in 1 .. B.N - 1 loop
            if not Holds (A.Box, B.Points (K)) then
               return;
            end if;
         end loop;
         Last := B.Points (B.N - 1);
         Ch := B.Closing_Horizontal;
         S := B.Closing_Sign;
         Arrival := (if Ch then Last.Y else Last.X);
         T := Primitive_Terminal (Objects, Facts, Obj (End_At (W, Head).Object));
         if not T.Known or else (if Ch then not T.Has_Y else not T.Has_X) then
            return;
         end if;
         if (if Ch then T.Y else T.X) /= Arrival then
            return;
         end if;
         Ho := Owner (End_At (W, Head).Object);
         if Ho = No_Row then
            return;
         end if;
         Edge := Ink_Edge (Ho, Ch, Arrival, S);
         if not Edge.Known then
            return;
         end if;
         Terminus := Sub (Edge.V, S);
         Border := (if Ch then (if S > 0 then A.Box.Right else Sub (A.Box.Left, 1))
                    else (if S > 0 then A.Box.Bottom else Sub (A.Box.Top, 1)));
         Tips_At (P, Tail, Head, Stub_Straight);
         P.Tips (0).Heading := Known_Point (Axis_Step (Ch, -S));
         P.Tips (1).Heading := Known_Point (Axis_Step (Ch, S));
         if Ch then
            Leg_Two (P, (Border, Arrival), (Terminus, Arrival));
         else
            Leg_Two (P, (Arrival, Border), (Arrival, Terminus));
         end if;
      end Covered_Pair;

      procedure Covered_Stub (P : in out Placer; W : Wire_Row; R : Two; Has_Points : Boolean) with
        Pre => Ctx
      is
         B    : Bends := Blank_Bends;
         Done : Boolean;
      begin
         if Has_Points or else R.Points < Four_Points or else not R.Has_Dir or else R.N_Lengths /= R.Points - 2
           or else W.Ends_Count /= 2
         then
            return;
         end if;
         for Swapped in Boolean loop
            Covered_Pair (P, W, R, Tail_Of (Swapped), Head_Of (Swapped), B, Done);
            exit when Done;
         end loop;
      end Covered_Stub;

      function Shell_Face (Container : Rect; Ch : Boolean; Cross : I32; To_Exact : I32) return Maybe_Int with
        Pre => Ctx
      is
         Shell : Big;
         Face  : Maybe_Int := No_Int;
         Stop  : Big;
         C     : Big;
         Wr    : Rect;
         Wlo   : I32;
         Whi   : I32;
         Wf    : I32;
      begin
         for K in Seg (Shells).First .. Seg (Shells).Stop - 1 loop
            if Big (Shell_L (K).Object) < Objects'Length and then Shell_L (K).Box = Container then
               Shell := Big (Shell_L (K).Object);
               Stop := Child_End (Objects, Shell);
               C := Shell + 1;
               while C < Stop loop
                  pragma Loop_Invariant (C > Shell and then C < Objects'Length);
                  pragma Loop_Variant (Increases => C);
                  if Lw.Place_Heap.Is_Wrap (Objects, Shell, C) then
                     Wr := Bounds_Of (Objects, C).Box;
                     Wlo := (if Ch then Wr.Top else Wr.Left);
                     Whi := (if Ch then Wr.Bottom else Wr.Right);
                     Wf := (if Ch then (if To_Exact = 1 then Wr.Right else Wr.Left)
                            else (if To_Exact = 1 then Wr.Bottom else Wr.Top));
                     if not (Cross <= Wlo or else Cross >= Whi) then
                        Face := (True, (if not Face.Known then Wf
                                        elsif To_Exact = 1 then I32'Max (Face.V, Wf) else I32'Min (Face.V, Wf)));
                     end if;
                  end if;
                  C := Child_End (Objects, C);
               end loop;
               return Face;
            end if;
         end loop;
         return No_Int;
      end Shell_Face;

      procedure Face_Pair
        (P : in out Placer; W : Wire_Row; R : Two; Ch : Boolean; Cs : I32; Exact_End : Big; Other : Big;
         Done : out Boolean)
      with
        Pre => Ctx
      is
         Exact     : constant Maybe_Rect := Meets_Of (End_At (W, Exact_End));
         Container : constant Maybe_Rect := Meets_Of (End_At (W, Other));
         Ap        : Maybe_Point;
         To_Exact  : I32;
         Cross     : I32;
         Lo, Hi    : I32;
         Want      : I32;
         Face      : Maybe_Int;
      begin
         Done := False;
         if not Exact.Known or else not Container.Known then
            return;
         end if;
         if Width (Exact.Box) <= 0 or else Width (Exact.Box) > Exact_Max or else Height (Exact.Box) <= 0
           or else Height (Exact.Box) > Exact_Max
         then
            return;
         end if;
         if Width (Container.Box) < Container_Min or else Height (Container.Box) < Container_Min then
            return;
         end if;
         Ap := Wire_Attach_Point (Obj (End_At (W, Exact_End).Object));
         if not Ap.Known then
            return;
         end if;
         if Ch then
            Cross := Ap.P.Y;
            if Cross <= Container.Box.Top or else Cross >= Container.Box.Bottom then
               return;
            end if;
            if Container.Box.Right <= Exact.Box.Left then
               To_Exact := 1;
               Lo := Container.Box.Right;
               Hi := Sub (Exact.Box.Left, 1);
            elsif Exact.Box.Right <= Container.Box.Left then
               To_Exact := -1;
               Lo := Exact.Box.Right;
               Hi := Sub (Container.Box.Left, 1);
            else
               return;
            end if;
         else
            Cross := Ap.P.X;
            if Cross <= Container.Box.Left or else Cross >= Container.Box.Right then
               return;
            end if;
            if Container.Box.Bottom <= Exact.Box.Top then
               To_Exact := 1;
               Lo := Container.Box.Bottom;
               Hi := Sub (Exact.Box.Top, 1);
            elsif Exact.Box.Bottom <= Container.Box.Top then
               To_Exact := -1;
               Lo := Exact.Box.Bottom;
               Hi := Sub (Container.Box.Top, 1);
            else
               return;
            end if;
         end if;
         Want := (if R.Points = 2 then (if Exact_End = 0 then -To_Exact else To_Exact) else To_Exact);
         if Cs /= Want or else Lo > Hi then
            return;
         end if;
         Face := Shell_Face (Container.Box, Ch, Cross, To_Exact);
         if Face.Known then
            if To_Exact = 1 then
               Lo := Face.V;
            else
               Hi := Sub (Face.V, 1);
            end if;
         end if;
         if Lo > Hi then
            return;
         end if;
         Done := True;
         if To_Exact = 1 then
            Tips_At (P, Other, Exact_End, Stub_Straight);
         else
            Tips_At (P, Exact_End, Other, Stub_Straight);
         end if;
         P.Tips (0).Heading := Known_Point (Axis_Step (Ch, -1));
         P.Tips (1).Heading := Known_Point (Axis_Step (Ch, 1));
         if Ch then
            Leg_Two (P, (Lo, Cross), (Hi, Cross));
         else
            Leg_Two (P, (Cross, Lo), (Cross, Hi));
         end if;
      end Face_Pair;

      procedure Container_Face_Stub (P : in out Placer; W : Wire_Row; R : Two) with
        Pre => Ctx
      is
         Ch     : Boolean;
         Cs     : I32;
         Toward : Boolean;
         Done   : Boolean;
      begin
         if not R.Has_Dir or else W.Ends_Count /= 2 then
            return;
         end if;
         Ch := (if R.Points = 2 then Horizontal (R.Dir) elsif R.Points mod 2 = 0 then Horizontal (R.Dir)
                else not Horizontal (R.Dir));
         Cs := (if R.Points > 2 and then R.N_Signs = 0 then 0 else Closing_Sign (R));
         Toward := R.Points = 2 or else (Horizontal (R.Dir) = Ch and then Dx (R.Dir) + Dy (R.Dir) = -Cs);
         if Cs = 0 or else not Toward then
            return;
         end if;
         for Swapped in Boolean loop
            Face_Pair (P, W, R, Ch, Cs, Tail_Of (Swapped), Head_Of (Swapped), Done);
            exit when Done;
         end loop;
      end Container_Face_Stub;

      procedure Record_Tree (W : Wire_Row; Pth : Path) with
        Pre => Ctx and then W.Ends_Count /= 0 and then Big (W.Ends_First) + Big (W.Ends_Count) <= Ends'Length
      is
         First : constant Big := Node_Slot (Pth.First);
         Stop  : constant Big := Big'Min (First + Node_Slot (Pth.Count), Nodes'Length);
         Head  : constant Big := Big (W.Ends_First);
         Seg   : U32 := W.Segments_First;
         Inner : Boolean;
         Last  : Boolean;
         From  : Point;
         H     : Point;
         At_E  : Big;
      begin
         Ends (Head).Placed := Code (Route_Placed);
         Ends (Head).Segment := W.Segments_First;
         if First + 1 < Stop and then not Nodes (First + 1).Starts_Run then
            H := Travel (Nodes (First + 1).P, Nodes (First).P);
            Ends (Head).Heading_X := H.X;
            Ends (Head).Heading_Y := H.Y;
         end if;
         for J in First .. Stop - 1 loop
            Inner := J > First and then not Nodes (J).Starts_Run;
            Last := J + 1 = Stop or else Nodes (J + 1).Starts_Run;
            if Inner or else Last then
               Seg := Seg + 1;
            end if;
            From := (if Inner then Nodes (J - 1).P else Nodes (J).P);
            if Last and then Nodes (J).Leaf_End /= 0 and then Big (Nodes (J).Leaf_End) < Big (W.Ends_Count) then
               At_E := Head + Big (Nodes (J).Leaf_End);
               H := Travel (From, Nodes (J).P);
               Ends (At_E).Placed := Code (Route_Placed);
               Ends (At_E).Segment := Seg - 1;
               Ends (At_E).Segment_Point := 1;
               Ends (At_E).Heading_X := H.X;
               Ends (At_E).Heading_Y := H.Y;
            end if;
         end loop;
      end Record_Tree;

      procedure Record_Tips (P : Placer; W : Wire_Row; Pth : Path) with
        Pre => Ctx
      is
         First   : constant Big := Big (W.Ends_First);
         Count   : constant Big := Big (W.Ends_Count);
         Run_End : constant Big := (if P.N_Starts > 1 then Big'Min (P.Starts (1), P.N_Legs) else P.N_Legs);
         K_At    : Big;
         At_Pt   : Point;
         From    : Point;
         H       : Point;
         Dot     : I32;
      begin
         if W.Segments_Count = 0 or else W.Ends_Count = 0 or else First + Count > Ends'Length then
            return;
         end if;
         if Pth.Kind = Tree_Path then
            Record_Tree (W, Pth);
            return;
         end if;
         if P.N_Starts /= 1 or else Run_End = 0 then
            return;
         end if;
         for K in Big range 0 .. 1 loop
            if P.Tips (K).End_At in 0 .. Count - 1 then
               K_At := First + P.Tips (K).End_At;
               Ends (K_At).Placed := Code (P.Tips (K).Placed);
               Ends (K_At).Segment :=
                 (if K = 0 then W.Segments_First else W.Segments_First + W.Segments_Count - 1);
               Ends (K_At).Segment_Point := U32 (K);
               if P.Tips (K).Behind then
                  Ends (K_At).Has := Ends (K_At).Has or Bit (Behind);
               end if;
               At_Pt := (if K = 0 then P.Legs (0) else P.Legs (Run_End - 1));
               From := (if Run_End < 2 then At_Pt elsif K = 0 then P.Legs (1) else P.Legs (Run_End - 2));
               H := (if P.Tips (K).Heading.Known then P.Tips (K).Heading.P else Travel (From, At_Pt));
               Ends (K_At).Heading_X := H.X;
               Ends (K_At).Heading_Y := H.Y;
               Dot := Add (Signed (Sub (At_Pt.X, From.X), Sign_Of (H.X)), Signed (Sub (At_Pt.Y, From.Y), Sign_Of (H.Y)));
               if P.Tips (K).Placed = Stub_Straight and then Dot < 0 and then Icon (Anchor_Of (Ends (K_At))) then
                  Ends (K_At).Has := Ends (K_At).Has or Bit (Behind);
               end if;
            end if;
         end loop;
      end Record_Tips;

      procedure Emit (P : Placer; Tree : Boolean; Ok_Out : in out Boolean) with
        Pre => Made <= Segs'Length and then Segs'First = 0,
        Post => Made <= Segs'Length
      is
         First : Big;
         Stop  : Big;
         Fj    : U16;
         Tj    : U16;
      begin
         for K in 0 .. P.N_Starts - 1 loop
            pragma Loop_Invariant (Made <= Segs'Length);
            First := P.Starts (K);
            Stop := (if K + 1 < P.N_Starts then P.Starts (K + 1) else P.N_Legs);
            Stop := Big'Min (Stop, P.N_Legs);
            if Stop - First = 1 then
               if Made = Segs'Length then
                  Ok_Out := False;
                  return;
               end if;
               Segs (Made) := (From_X => P.Legs (First).X, From_Y => P.Legs (First).Y, To_X => P.Legs (First).X,
                               To_Y => P.Legs (First).Y, From_Junction => 0, To_Junction => 0);
               Made := Made + 1;
            end if;
            for Q in First + 1 .. Stop - 1 loop
               pragma Loop_Invariant (Made <= Segs'Length);
               if Made = Segs'Length then
                  Ok_Out := False;
                  return;
               end if;
               Fj := (if Tree then P.Shapes (Q - 1) else 0);
               Tj := (if Tree then P.Shapes (Q) else 0);
               Segs (Made) := (From_X => P.Legs (Q - 1).X, From_Y => P.Legs (Q - 1).Y, To_X => P.Legs (Q).X,
                               To_Y => P.Legs (Q).Y, From_Junction => Fj, To_Junction => Tj);
               Made := Made + 1;
            end loop;
         end loop;
      end Emit;

      procedure Points_Wire (P : in out Placer; W : Wire_Row; Pth : Path; Hidden : out Boolean) with
        Pre => Ctx
      is
         Sink : Maybe_Rect;
      begin
         case Pth.Face is
            when No_Face =>
               null;
            when Head_Face =>
               P.Tips (0).Placed := Face;
            when Tail_Face =>
               P.Tips (1).Placed := Face;
         end case;
         for K in Node_Slot (Pth.First) .. Node_Slot (Pth.First) + Node_Slot (Pth.Count) - 1 loop
            if K < Nodes'Length then
               Push_Pt (P, Nodes (K).P);
            end if;
         end loop;
         if P.N_Pts >= 2 and then W.Ends_Count >= 2 then
            if Pth.Slack.Known then
               Slide_Slack_Head (P, W, Pth.Slack.P);
            else
               Reanchor (P, W);
            end if;
            if P.N_Pts /= 0 then
               Sink := Anchor_Of (End_At (W, Big (W.Ends_Count) - 1));
               if Icon (Sink) then
                  Extend_Into_Sink (P, W, Pth, Sink.Box);
               end if;
            end if;
         end if;
         if P.N_Pts >= 2 and then W.Ends_Count >= 2 then
            Trim_To_Furniture (P, W, True);
            Trim_To_Furniture (P, W, False);
         end if;
         Hidden := P.N_Pts >= 2 and then Under_Sink (P, W);
         if P.N_Pts >= 2 then
            if not Hidden then
               Leg_Points (P);
            end if;
         elsif P.N_Pts = 1 then
            Leg_Points (P);
         end if;
      end Points_Wire;

      procedure Stubs (P : in out Placer; W : Wire_Row; Pth : Path; Stub : out Boolean) with
        Pre => Ctx
      is
         Buf  : Lw.Wire_Build.Word_Buffer;
         T    : Lw.Wire_Build.Table_Place;
         R    : Two;
         Dec  : Boolean;
      begin
         Stub := False;
         if Big (W.Object) >= Objects'Length then
            return;
         end if;
         Lw.Wire_Build.Table_Of (Records, Pool, Facts (Big (W.Object)).Wire_Table, Buf, T);
         case T.Source is
            when Lw.Wire_Build.No_Table =>
               return;
            when Lw.Wire_Build.Pool_Table =>
               Decode_Two (Pool, T.Base, T.Len, R, Dec);
            when Lw.Wire_Build.Buffer_Table =>
               Decode_Two (Buf, T.Base, T.Len, R, Dec);
         end case;
         if not Dec then
            return;
         end if;
         Straight_Stub (P, W, R);
         if P.N_Starts = 0 then
            Three_Point_Stub (P, W, R);
         end if;
         if P.N_Starts = 0 then
            Covered_Stub (P, W, R, Pth.Kind = Points_Path);
         end if;
         if P.N_Starts = 0 then
            Container_Face_Stub (P, W, R);
         end if;
         Stub := P.N_Starts /= 0;
      end Stubs;

      P             : Placer;
      Current_Range : U32 := None;
      Range_Of_W    : U32;
      Stub_Eligible : Boolean;
      Hidden        : Boolean;
      Stub          : Boolean;
      Pth           : Path;
      W             : Wire_Row;
   begin
      Made := 0;
      Ok := True;
      for I in Wires'Range loop
         pragma Loop_Invariant (Made <= Segs'Length and then Ctx);
         W := Wires (I);
         Pth := Paths (I);
         Range_Of_W := (if Big (W.Object) < Objects'Length then Facts (Big (W.Object)).Range_Of else None);
         if Range_Of_W /= Current_Range then
            Current_Range := Range_Of_W;
            Advance (Cover_L, N (Cover), Range_Of_W, Seg (Cover));
            Advance (Icon_L, N (Icons), Range_Of_W, Seg (Icons));
            Advance (Furn_L, N (Furniture), Range_Of_W, Seg (Furniture));
            Advance (Shell_L, N (Shells), Range_Of_W, Seg (Shells));
         end if;
         P := Blank_Placer;
         Tips_At (P, 0, (if W.Ends_Count = 0 then 0 else Big (W.Ends_Count) - 1), Route_Placed);
         W.Segments_First := U32 (Made);
         Hidden := False;
         case Pth.Kind is
            when Tree_Path =>
               if not (Pth.Head_Walk and then Pth.Patched) then
                  for K in Big (Pth.First) .. Big (Pth.First) + Big (Pth.Count) - 1 loop
                     if K < Nodes'Length then
                        if Nodes (K).Starts_Run then
                           Start_Leg (P);
                        end if;
                        Push_Leg (P, Nodes (K).P, U16 (Nodes (K).Shape));
                     end if;
                  end loop;
               end if;
            when Points_Path =>
               Points_Wire (P, W, Pth, Hidden);
            when No_Path =>
               null;
         end case;
         Stub := False;
         Stub_Eligible := Pth.Kind = No_Path or else Hidden;
         if Stub_Eligible and then not Pth.Source_Patched and then P.N_Starts = 0 then
            Stubs (P, W, Pth, Stub);
         end if;
         Emit (P, Pth.Kind = Tree_Path, Ok);
         if not Ok then
            return;
         end if;
         W.Segments_Count := U32 (Made) - W.Segments_First;
         if not Hidden then
            if Stub then
               W.Fidelity := Code (Lw.Wire_Work.Stub);
            elsif W.Segments_Count = 0 then
               W.Fidelity := Code (No_Fidelity);
            end if;
         end if;
         Wires (I) := W;
         Record_Tips (P, W, Pth);
      end loop;
   end Finish;

end Lw.Place;
