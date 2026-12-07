with Lw.Heap_Format;  use Lw.Heap_Format;
with Lw.Octets;       use Lw.Octets;
with Lw.Graph_Ids;    use Lw.Graph_Ids;
with Lw.Graph_Query;  use Lw.Graph_Query;
with Lw.Geometry;     use Lw.Geometry;
with Lw.Route;        use Lw.Route;
with Lw.Attach;       use Lw.Attach;
with Lw.Node_Query;   use Lw.Node_Query;
with Lw.Wire_Fit;     use Lw.Wire_Fit;

package body Lw.Wire_Build is

   Type_Mask : constant U32 := 16#ff#;
   Depth_Shift : constant := 2 ** 8;
   Depth_Mask : constant U32 := 16#f#;
   Min_Scalar_Depth : constant := 1;
   Two_Ends : constant := 2;
   Min_Branch_Ends : constant := 3;
   Word_Bytes : constant := 4;

   procedure Table_Of (Records : Record_Array; Pool : Byte_Array; Row : U32; Buf : out Word_Buffer; T : out Table_Place) is
      Rec : Record_Row;
   begin
      Buf := [others => 0];
      T := (Source => No_Table, Base => 0, Len => 0);
      if Row = None or else Big (Row) >= Records'Length then
         return;
      end if;
      Rec := Records (Big (Row));
      if Rec.Shape = Code (Counted) then
         if Fits (Pool'Length, Big (Rec.Value), Big (Rec.Extent)) then
            T := (Source => Pool_Table, Base => Big (Rec.Value), Len => Big (Rec.Extent));
         end if;
      elsif Rec.Shape = Code (Number) then
         if Rec.Extent = 0 or else Rec.Extent > Word_Bytes or else Has (Rec.Form, Flag_Set) then
            return;
         end if;
         Put_Be32 (Buf, 0, Rec.Value);
         T := (Source => Buffer_Table, Base => Word_Bytes - Big (Rec.Extent), Len => Big (Rec.Extent));
      end if;
   end Table_Of;

   function Scalar_Depth (Code : U32) return U32 is
     (if Code in 16#01# .. 16#0e# | 16#15# .. 16#17# | 16#20# .. 16#21# then 1
      elsif Code in 16#30# | 16#32# | 16#33# then 2
      elsif Code in 16#50# | 16#51# | 16#53# | 16#54# then 3
      else 0);

   procedure Array_Dims (Kind : U32; Known : out Boolean; Dims : out U32) is
      Code  : constant U32 := Kind and Type_Mask;
      Depth : constant U32 := (Kind / Depth_Shift) and Depth_Mask;
      Base  : constant U32 := Scalar_Depth (Code);
   begin
      Known := False;
      Dims := 0;
      if Base = 0 then
         Known := Depth = Min_Scalar_Depth;
      elsif Depth >= Base then
         Known := True;
         Dims := Depth - Base;
      end if;
   end Array_Dims;

   procedure Put_Corners (R : Rect; Left, Top, Right, Bottom : out I32) is
   begin
      Left := R.Left;
      Top := R.Top;
      Right := R.Right;
      Bottom := R.Bottom;
   end Put_Corners;

   function End_Row
     (Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Attach_Of : U32_Array; Predates : Boolean;
      W    : U32; E : Maybe_Row; Oid : U32) return Wire_End_Row
   with
     Pre => Pool'First = 0 and then Attach_Of'First = 0 and then Attached (Pool, Objects, Facts, Attach_Of) and then E < Objects'Length
   is
      Row   : Wire_End_Row :=
        (Wire => W, Terminal => None, Object => Raw_Row (E), Oid => Oid, Type_Of => None, Has => 0, Anchor_Left => 0,
         Anchor_Top => 0, Anchor_Right => 0, Anchor_Bottom => 0, Meets_Left => 0, Meets_Top => 0, Meets_Right => 0,
         Meets_Bottom => 0, Segment => None, Segment_Point => 0, Placed => 0, Heading_X => 0, Heading_Y => 0);
      A     : Maybe_Rect;
      M     : Maybe_Rect;
   begin
      if E = No_Row then
         return Row;
      end if;
      A := Anchor (Pool, Objects, Predates, E);
      if A.Known then
         Row.Has := Row.Has or Bit (Has_Anchor);
         Put_Corners (A.Box, Row.Anchor_Left, Row.Anchor_Top, Row.Anchor_Right, Row.Anchor_Bottom);
      end if;
      M := Attach_Rect (Pool, Objects, Facts, Attach_Of, Predates, E);
      if M.Known then
         Row.Has := Row.Has or Bit (Has_Meets);
         Put_Corners (M.Box, Row.Meets_Left, Row.Meets_Top, Row.Meets_Right, Row.Meets_Bottom);
      end if;
      return Row;
   end End_Row;

   procedure Push_Node (Nodes : in out Path_Node_Array; S : in out Wire_State; N : Path_Node) with
     Pre  => Nodes'First = 0 and then S.Nodes <= Nodes'Length,
     Post => S.Nodes <= Nodes'Length and then S.Nodes >= S.Nodes'Old and then S.Wires = S.Wires'Old
       and then S.Ends = S.Ends'Old
   is
   begin
      if S.Nodes = Nodes'Length then
         S.Failed := True;
         return;
      end if;
      Nodes (S.Nodes) := N;
      S.Nodes := S.Nodes + 1;
   end Push_Node;

   procedure Collect_Ends
     (Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Attach_Of  : U32_Array;
      Predates   : Boolean;
      R          : Big;
      W          : U32;
      Ends       : in out Wire_End_Row_Array;
      S          : in out Wire_State;
      E          : in out Lw.Wire_Fit.Ends)
   with
     Pre  => Pool'First = 0 and then Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Attach_Of'First = 0 and then Attached (Pool, Objects, Facts, Attach_Of) and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
       and then Has_Row (Objects, R) and then Ends'First = 0 and then S.Ends <= Ends'Length,
     Post => S.Ends <= Ends'Length and then S.Wires = S.Wires'Old and then S.Nodes = S.Nodes'Old
   is
      Stop : constant Big := Big'Min (Big (Facts (R).Ref_End), Ref_Rows'Length);
      K    : Big;
      Row  : Maybe_Row;
   begin
      E.N := 0;
      for At_Ref in Big (Facts (R).Ref_First) .. Stop - 1 loop
         pragma Loop_Invariant (S.Ends <= Ends'Length and then S.Wires = S.Wires'Loop_Entry
                                and then S.Nodes = S.Nodes'Loop_Entry);
         K := Big (Ref_Rows (At_Ref));
         if K < References'Length and then References (K).Kind = Ref_Value (Child_Ref) then
            Row := Find_Near (Objects, Facts, Key, Order, R, References (K).Target_Oid);
            if S.Ends = Ends'Length then
               S.Failed := True;
               return;
            end if;
            Ends (S.Ends) := End_Row (Pool, Objects, Facts, Attach_Of, Predates, W, Row, References (K).Target_Oid);
            S.Ends := S.Ends + 1;
            if E.N < Max_Ends then
               E.Rows (E.N) := Row;
               E.N := E.N + 1;
            end if;
         end if;
      end loop;
   end Collect_Ends;

   procedure Points_Path
     (Bends_Of : Lw.Route.Bends; Nodes : in out Path_Node_Array; S : in out Wire_State; P : out Path)
   with
     Pre  => Nodes'First = 0 and then S.Nodes <= Nodes'Length,
     Post => S.Nodes <= Nodes'Length and then S.Wires = S.Wires'Old and then S.Ends = S.Ends'Old
   is
      First : constant Length := S.Nodes;
   begin
      for K in 0 .. Bends_Of.N - 1 loop
         pragma Loop_Invariant (S.Nodes <= Nodes'Length and then S.Nodes >= First and then S.Wires = S.Wires'Loop_Entry
                                and then S.Ends = S.Ends'Loop_Entry);
         Push_Node (Nodes, S, (P => Bends_Of.Points (K), Shape => 0, Starts_Run => K = 0));
      end loop;
      P := (Kind => Points_Path, First => U32 (First), Count => U32 (S.Nodes - First), Closing => Bends_Of.Closing_Step,
            Slack => Bends_Of.Head_Slack, Head_Walk => False, Patched => False, Source_Patched => False);
   end Points_Path;

   procedure Tree_Path
     (T : Tree; Head_Walk : Boolean; Nodes : in out Path_Node_Array; S : in out Wire_State; P : out Path)
   with
     Pre  => Nodes'First = 0 and then S.Nodes <= Nodes'Length,
     Post => S.Nodes <= Nodes'Length and then S.Wires = S.Wires'Old and then S.Ends = S.Ends'Old
   is
      First : constant Length := S.Nodes;
      Stop  : Big;
      Start : Big;
   begin
      for K in 0 .. T.Runs - 1 loop
         pragma Loop_Invariant (S.Nodes <= Nodes'Length and then S.Nodes >= First and then S.Wires = S.Wires'Loop_Entry
                                and then S.Ends = S.Ends'Loop_Entry);
         Start := Run_First (T, K);
         Stop := Run_Stop (T, K);
         for Q in Start .. Stop - 1 loop
            pragma Loop_Invariant (S.Nodes <= Nodes'Length and then S.Nodes >= First
                                   and then S.Wires = S.Wires'Loop_Entry and then S.Ends = S.Ends'Loop_Entry);
            Push_Node (Nodes, S, (P => T.Points (Q), Shape => Code (Shape_At (T, T.Points (Q))), Starts_Run => Q = Start));
         end loop;
      end loop;
      P := (Kind => Tree_Path, First => U32 (First), Count => U32 (S.Nodes - First), Closing => No_Point,
            Slack => No_Point, Head_Walk => Head_Walk, Patched => False, Source_Patched => False);
   end Tree_Path;

   procedure Route_Two
     (Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Attach_Of : U32_Array; Predates : Boolean;
      Src  : Byte_Array; Base : Big; Len : Big; E : in out Lw.Wire_Fit.Ends; Nodes : in out Path_Node_Array;
      S    : in out Wire_State; Row : in out Wire_Row; P : in out Path; Decoded : out Boolean)
   with
     Pre  => Pool'First = 0 and then Attach_Of'First = 0 and then Src'First = 0 and then Attached (Pool, Objects, Facts, Attach_Of) and then Fits (Src'Length, Base, Len)
       and then Nodes'First = 0 and then S.Nodes <= Nodes'Length,
     Post => S.Nodes <= Nodes'Length and then S.Wires = S.Wires'Old and then S.Ends = S.Ends'Old
   is
      R      : Two;
      B      : Lw.Route.Bends := Blank_Bends;
      F      : Fidelity;
      Ok     : Boolean;
   begin
      Decode_Two (Src, Base, Len, R, Decoded);
      if not Decoded then
         return;
      end if;
      Fill (Pool, Objects, Facts, Attach_Of, Predates, E);
      Two_Points (Pool, Objects, Facts, Attach_Of, Predates, R, E, B, F);
      if F = No_Fidelity then
         Closes_On_Measured_Axis (Objects, Facts, R, E, B, Ok);
         if Ok then
            F := Closed_Route;
         end if;
      end if;
      Row.Fidelity := Code (F);
      if F /= No_Fidelity then
         Points_Path (B, Nodes, S, P);
      end if;
   end Route_Two;

   procedure Route_Branch
     (Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Attach_Of : U32_Array; Predates : Boolean;
      Src  : Byte_Array; Base : Big; Len : Big; E : Lw.Wire_Fit.Ends; Nodes : in out Path_Node_Array;
      S    : in out Wire_State; Row : in out Wire_Row; P : in out Path)
   with
     Pre  => Src'First = 0 and then Attached (Pool, Objects, Facts, Attach_Of) and then Fits (Src'Length, Base, Len)
       and then Nodes'First = 0 and then S.Nodes <= Nodes'Length,
     Post => S.Nodes <= Nodes'Length and then S.Wires = S.Wires'Old and then S.Ends = S.Ends'Old
   is
      R         : Branch;
      T         : Tree := Blank_Tree;
      F         : Fidelity;
      Ok        : Boolean;
      Head_Walk : Boolean;
   begin
      Decode_Branch (Src, Base, Len, R, Ok);
      if not Ok then
         return;
      end if;
      Fit_Tree (Objects, Facts, Predates, R, E, T, Head_Walk, F);
      Row.Fidelity := Code (F);
      if F /= No_Fidelity then
         Tree_Path (T, Head_Walk, Nodes, S, P);
      end if;
   end Route_Branch;

   procedure One_Wire
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Attach_Of  : U32_Array;
      Predates   : Boolean;
      Slots      : Slot_Array;
      R          : Big;
      Wires      : in out Wire_Row_Array;
      Ends       : in out Wire_End_Row_Array;
      Paths      : in out Path_Array;
      Nodes      : in out Path_Node_Array;
      S          : in out Wire_State)
   with
     Pre  => Records'First = 0 and then Pool'First = 0 and then Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Attach_Of'First = 0 and then Attached (Pool, Objects, Facts, Attach_Of) and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
       and then Has_Row (Objects, R) and then Slots'First = 0 and then Slots'Length = Objects'Length
       and then Room (S, Wires, Ends, Paths, Nodes) and then S.Wires < Wires'Length,
     Post => Room (S, Wires, Ends, Paths, Nodes)
   is
      W     : constant U32 := U32 (S.Wires);
      Row   : Wire_Row :=
        (Object => U32 (R), Type_Code => 0, Dimensions => 0, Fidelity => Code (No_Fidelity), Known => 0, Depth => 0,
         Reserved0 => 0, Reserved1 => 0, Reserved2 => 0, Type_Of => None,
         Frame => Frame_Above (Objects, Slots, R), Inside => None, Net => None, Net_Type => None, Net_Carries => 0,
         Net_Reserved0 => 0, Net_Reserved1 => 0, Net_Reserved2 => 0, Net_Flags => 0, Source => None,
         Ends_First => U32 (S.Ends), Ends_Count => 0, Segments_First => 0, Segments_Count => 0);
      P     : Path := Blank_Path;
      E     : Lw.Wire_Fit.Ends := Blank_Ends;
      Buf   : Word_Buffer;
      T     : Table_Place;
      Kind  : U32;
      Known : Boolean;
      Dims  : U32;
      Two_Decoded : Boolean;
   begin
      if Facts (R).Signal_Kind.Known then
         Kind := Facts (R).Signal_Kind.Value;
         Row.Type_Code := U8 (Kind and Type_Mask);
         Row.Depth := U8 ((Kind / Depth_Shift) and Depth_Mask);
         Row.Known := Row.Known or Bit (Type_Code_Known);
         Array_Dims (Kind, Known, Dims);
         if Known then
            Row.Dimensions := U8 (Dims and Type_Mask);
            Row.Known := Row.Known or Bit (Dimensions_Known);
         end if;
      end if;
      Collect_Ends
        (Pool, Objects, Facts, Ref_Rows, References, Key, Order, Attach_Of, Predates, R, W, Ends, S, E);
      if S.Failed then
         return;
      end if;
      Row.Ends_Count := U32 (S.Ends) - Row.Ends_First;
      Table_Of (Records, Pool, Facts (R).Wire_Table, Buf, T);
      if T.Source /= No_Table then
         Two_Decoded := False;
         if Row.Ends_Count = Two_Ends then
            if T.Source = Pool_Table then
               Route_Two (Pool, Objects, Facts, Attach_Of, Predates, Pool, T.Base, T.Len, E, Nodes, S, Row, P,
                          Two_Decoded);
            else
               Route_Two (Pool, Objects, Facts, Attach_Of, Predates, Buf, T.Base, T.Len, E, Nodes, S, Row, P,
                          Two_Decoded);
            end if;
         end if;
         if not Two_Decoded and then Row.Ends_Count >= Min_Branch_Ends and then Big (Row.Ends_Count) = E.N then
            Fill (Pool, Objects, Facts, Attach_Of, Predates, E);
            if T.Source = Pool_Table then
               Route_Branch (Pool, Objects, Facts, Attach_Of, Predates, Pool, T.Base, T.Len, E, Nodes, S, Row, P);
            else
               Route_Branch (Pool, Objects, Facts, Attach_Of, Predates, Buf, T.Base, T.Len, E, Nodes, S, Row, P);
            end if;
         end if;
      end if;
      Wires (S.Wires) := Row;
      Paths (S.Wires) := P;
      S.Wires := S.Wires + 1;
   end One_Wire;

   procedure Build
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Attach_Of  : U32_Array;
      Predates   : Boolean;
      Slots      : Slot_Array;
      Wires      : in out Wire_Row_Array;
      Ends       : in out Wire_End_Row_Array;
      Paths      : in out Path_Array;
      Nodes      : in out Path_Node_Array;
      Wire_Of    : in out U32_Array;
      S          : out Wire_State)
   is
   begin
      S := (Wires => 0, Ends => 0, Nodes => 0, Failed => False);
      for R in Objects'Range loop
         pragma Loop_Invariant (Room (S, Wires, Ends, Paths, Nodes));
         Wire_Of (R) := None;
         if In_Diagram (Objects, R) and then Of_Class (Class_Of (Objects, R), Signal) then
            if S.Wires = Wires'Length then
               S.Failed := True;
               return;
            end if;
            Wire_Of (R) := U32 (S.Wires);
            One_Wire
              (Records, Pool, Objects, Facts, Ref_Rows, References, Key, Order, Attach_Of, Predates, Slots, R, Wires,
               Ends, Paths, Nodes, S);
            exit when S.Failed;
         end if;
      end loop;
   end Build;

end Lw.Wire_Build;
