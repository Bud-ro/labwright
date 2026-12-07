with Lw.Rows;        use Lw.Rows;
with Lw.Graph_Ids;   use Lw.Graph_Ids;
with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Geometry;    use Lw.Geometry;
with Lw.Attach;      use Lw.Attach;
with Lw.Node_Query;  use Lw.Node_Query;
with Lw.Node_Match;

package body Lw.Node_Emit is

   function Facing (Objects : Object_Row_Array; Slots : Slot_Array; Frames : Frame_Row_Array; N : Node_Row; E : Big)
      return U32
   with
     Pre => Slotted (Objects, Slots) and then Has_Row (Objects, E) and then Frames'First = 0
   is
      F : U32;
   begin
      if N.Kind /= Code (Structure_Node) then
         return N.Frame;
      end if;
      F := Frame_Above (Objects, Slots, E);
      if F /= None and then Big (F) < Frames'Length and then Frames (Big (F)).Structure = N.What then
         return F;
      end if;
      return N.Frame;
   end Facing;

   function Glyph_Of (Facts : Facts_Array; R : Big) return U32 is
     (if Facts (R).Term_Bmp.Known then Facts (R).Term_Bmp.Value else None)
   with Pre => Facts'First = 0 and then R in 0 .. Facts'Length - 1;

   function Stands_For
     (Objects : Object_Row_Array; Facts : Facts_Array; Ref_Rows : U32_Array; References : Reference_Row_Array;
      Key     : U64_Array; Order : U32_Array; E : Big) return U32
   with
     Pre => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, E)
   is
      Found : Boolean;
      Oid   : U32;
   begin
      First_Ref (Facts, Ref_Rows, References, E, Ref_Value (Dco_Ref), Found, Oid);
      if not Found then
         return None;
      end if;
      return Raw_Row (Find (Objects, Key, Order, Oid));
   end Stands_For;

   procedure Place
     (Pool      : Byte_Array;
      Objects   : Object_Row_Array;
      Facts     : Facts_Array;
      Predates  : Boolean;
      Attach_Of : U32_Array;
      E         : Big;
      T         : in out Terminal_Row)
   with
     Pre => Pool'First = 0 and then Has_Row (Objects, E) and then Facts'First = 0
       and then Facts'Length = Objects'Length and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length
   is
      Child  : constant Dco_Child := Dco_Child_Of (Objects, Facts, Predates, E);
      Meets  : constant Maybe_Rect := Attach_Rect (Pool, Objects, Facts, Attach_Of, Predates, E);
      Box    : Maybe_Rect;
      Point  : Maybe_Point;
   begin
      if Meets.Known then
         Box := Meets;
      elsif Of_Class (Class_Of (Objects, E), Panel_Terminal) and then not Predates then
         Box := Bounds_Of (Objects, E);
      elsif Child.Known then
         Box := Known_Rect (Child.Box);
      else
         Box := No_Rect;
      end if;
      if Box.Known then
         T.Left := Box.Box.Left;
         T.Top := Box.Box.Top;
         T.Right := Box.Box.Right;
         T.Bottom := Box.Box.Bottom;
         T.Flags := T.Flags or Flag (Has_Rect);
      end if;
      Point := Point_From (Objects, Attach_Of, Predates, Meets, E);
      if not Point.Known then
         Point := (if Child.Known then Known_Point (Child.Centre) else Primitive_Attach (Objects, Facts, E));
      end if;
      if Point.Known then
         T.Flags := T.Flags or Flag (Has_Attach);
         T.Attach_X := Point.P.X;
         T.Attach_Y := Point.P.Y;
      end if;
   end Place;

   function Terminal_Of
     (Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Types      : Type_Array;
      Frames     : Frame_Row_Array;
      Slots      : Slot_Array;
      N          : Node_Row;
      P          : Pending;
      Node       : Big;
      Index      : Big;
      E          : Big) return Terminal_Row
   with
     Pre => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Types'First = 0 and then Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
       and then Has_Row (Objects, E) and then Frames'First = 0 and then Slotted (Objects, Slots)
       and then Node in 0 .. Length'Last and then Index in 0 .. Length'Last
   is
      T    : Terminal_Row :=
        (Object => U32 (E), Node => U32 (Node), Index => U32 (Index), Wire => None,
         Stands_For => Stands_For (Objects, Facts, Ref_Rows, References, Key, Order, E),
         Type_Of => Objects (E).Type_Of,
         Direction =>
           Code (if Is_Sink (Objects, Facts, Ref_Rows, References, Key, Order, E) then Sink else Source),
         Role => P.Role, Flags => P.Flags, Reserved => 0, Pair => None, Frame => Facing (Objects, Slots, Frames, N, E),
         Border => Slots (E).Border_Of, Part_Flags => 0, Glyph => Glyph_Of (Facts, E), Name => Empty, Attach_X => 0,
         Attach_Y => 0, Left => 0, Top => 0, Right => 0, Bottom => 0);
      Part : Big;
   begin
      if Child_End (Objects, E) > E + 1 then
         Part := E + 1;
         T.Part_Flags := Objects (Part).Flags;
         if T.Glyph = None then
            T.Glyph := Glyph_Of (Facts, Part);
         end if;
         T.Name := Lw.Node_Match.Type_Name (Pool, Types, Objects (Part).Type_Of);
      end if;
      return T;
   end Terminal_Of;

   procedure Count_Terminals (Nodes : in out Node_Row_Array; Pend : Pending_Array; Pending_Made : Length) with
     Pre => Nodes'First = 0 and then Pend'First = 0 and then Pending_Made <= Pend'Length
   is
      N     : Big;
      First : Length := 0;
   begin
      for K in Nodes'Range loop
         Nodes (K).Terminals_Count := 0;
      end loop;
      for K in 0 .. Pending_Made - 1 loop
         N := Big (Pend (K).Node);
         if N < Nodes'Length and then Nodes (N).Terminals_Count < U32'Last then
            Nodes (N).Terminals_Count := Nodes (N).Terminals_Count + 1;
         end if;
      end loop;
      for K in Nodes'Range loop
         pragma Loop_Invariant (First <= Length'Last);
         Nodes (K).Terminals_First := U32 (First);
         First := Big'Min (First + Big (Nodes (K).Terminals_Count), Length'Last);
         Nodes (K).Terminals_Count := 0;
      end loop;
   end Count_Terminals;

   procedure Join_Pairs (Terms : in out Terminal_Row_Array; Made : Length; Slots : Slot_Array; Pairs : Pair_Array) with
     Pre => Terms'First = 0 and then Made <= Terms'Length and then Slots'First = 0 and then Pairs'First = 0
   is
      Ta, Tb : U32;
   begin
      for P of Pairs loop
         if Big (P.A) < Slots'Length and then Big (P.B) < Slots'Length then
            Ta := Slots (Big (P.A)).Terminal_Of;
            Tb := Slots (Big (P.B)).Terminal_Of;
            if Ta /= None and then Tb /= None and then Big (Ta) < Made and then Big (Tb) < Made then
               if Terms (Big (Ta)).Pair = None then
                  Terms (Big (Ta)).Pair := Tb;
               end if;
               if Terms (Big (Tb)).Pair = None then
                  Terms (Big (Tb)).Pair := Ta;
               end if;
            end if;
         end if;
      end loop;
   end Join_Pairs;

   procedure Border_Anchors (Nodes : in out Node_Row_Array; Slots : Slot_Array) with
     Pre => Nodes'First = 0 and then Slots'First = 0
   is
      A : U32;
   begin
      for K in Nodes'Range loop
         if Nodes (K).Kind = Code (Border_Node) and then Big (Nodes (K).Object) < Slots'Length then
            A := Slots (Big (Nodes (K).Object)).Anchor_Of;
            if A /= None and then Big (A) < Slots'Length then
               Nodes (K).What := Slots (Big (A)).Terminal_Of;
            end if;
         end if;
      end loop;
   end Border_Anchors;

   procedure Emit
     (Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Types      : Type_Array;
      Frames     : Frame_Row_Array;
      Predates   : Boolean;
      Attach_Of  : U32_Array;
      Slots      : in out Slot_Array;
      Nodes      : in out Node_Row_Array;
      Pend       : Pending_Array;
      Pairs      : Pair_Array;
      Terms      : in out Terminal_Row_Array;
      Made       : out Length;
      Ok         : out Boolean)
   is
      N   : Big;
      E   : Big;
      Row : Big;
   begin
      Made := 0;
      Ok := False;
      if Pend'Length > Terms'Length then
         return;
      end if;
      Count_Terminals (Nodes, Pend, Pend'Length);
      for K in Pend'Range loop
         N := Big (Pend (K).Node);
         E := Big (Pend (K).Holder);
         if N >= Nodes'Length or else E >= Objects'Length then
            return;
         end if;
         Row := Big (Nodes (N).Terminals_First) + Big (Nodes (N).Terminals_Count);
         if Row >= Terms'Length then
            return;
         end if;
         Terms (Row) :=
           Terminal_Of
             (Pool, Objects, Facts, Ref_Rows, References, Key, Order, Types, Frames, Slots, Nodes (N), Pend (K), N,
              Big (Nodes (N).Terminals_Count), E);
         Place (Pool, Objects, Facts, Predates, Attach_Of, E, Terms (Row));
         Nodes (N).Terminals_Count := Nodes (N).Terminals_Count + 1;
         Slots (E).Terminal_Of := U32 (Row);
      end loop;
      Made := Pend'Length;
      Join_Pairs (Terms, Made, Slots, Pairs);
      Border_Anchors (Nodes, Slots);
      Ok := True;
   end Emit;

end Lw.Node_Emit;
