with Lw.Heap_Format;  use Lw.Heap_Format;
with Lw.Octets;       use Lw.Octets;
with Lw.Object_Work;  use Lw.Object_Work;
with Lw.Graph_Ids;    use Lw.Graph_Ids;

package body Lw.Graph_Facts is

   Percent : constant U8 := Character'Pos ('%');
   Text_Tab : constant U8 := 16#09#;
   Text_Lf : constant U8 := 16#0a#;
   Text_Cr : constant U8 := 16#0d#;
   Text_First : constant U8 := 16#20#;
   Text_End : constant U8 := 16#7f#;
   Path_Fixed : constant := 12;
   Path_Count_At : constant := 10;
   Path_Magic : constant U32 := 16#5054_4830#;
   Word_Bytes : constant := 4;
   Prim_Res_Bytes : constant := 2;
   Integer_Conversions : constant String := "bdoxX";

   function Printable (B : U8) return Boolean is (B >= Text_First and then B < Text_End);

   function Record_Text (Pool : Byte_Array; At_Offset : Big; Len : Big) return Boolean is
   begin
      if Len = 0 then
         return False;
      end if;
      for I in At_Offset .. At_Offset + Len - 1 loop
         if not (Pool (I) in Text_Cr | Text_Tab | Text_Lf or else Printable (Pool (I))) then
            return False;
         end if;
      end loop;
      return True;
   end Record_Text;

   function Record_Path (Pool : Byte_Array; At_Offset : Big; Len : Big) return Boolean is
      Name_Len : Big;
   begin
      if Len <= Path_Fixed or else Be32 (Pool, At_Offset) /= Path_Magic
        or else Be16 (Pool, At_Offset + Path_Count_At) = 0
      then
         return False;
      end if;
      Name_Len := Big (Pool (At_Offset + Path_Fixed));
      if Path_Fixed + 1 + Name_Len > Len then
         return False;
      end if;
      for I in At_Offset + Path_Fixed + 1 .. At_Offset + Path_Fixed + Name_Len loop
         if not Printable (Pool (I)) then
            return False;
         end if;
      end loop;
      return True;
   end Record_Path;

   function Alphabetic (B : U8) return Boolean is
     (B in Character'Pos ('a') .. Character'Pos ('z') | Character'Pos ('A') .. Character'Pos ('Z'));

   function Integer_Conversion (B : U8) return Boolean is
     (for some C of Integer_Conversions => Character'Pos (C) = B);

   function Integer_Format (Pool : Byte_Array; At_Offset : Big; Len : Big) return Boolean with
     Pre => Pool'First = 0 and then Fits (Pool'Length, At_Offset, Len)
   is
      Seen : Boolean := False;
   begin
      for I in At_Offset .. At_Offset + Len - 1 loop
         if Seen and then Alphabetic (Pool (I)) then
            return Integer_Conversion (Pool (I));
         end if;
         if Pool (I) = Percent then
            Seen := True;
         end if;
      end loop;
      return False;
   end Integer_Format;

   function Format_Word (Rec : Record_Row) return Boolean is
      B : U8;
   begin
      if Rec.Extent = 0 or else Rec.Extent > Word_Bytes then
         return False;
      end if;
      for K in reverse 0 .. Natural (Rec.Extent) - 1 loop
         B := Byte_Of (Rec.Value, K * Byte_Bits);
         if K = Natural (Rec.Extent) - 1 and then B /= Percent then
            return False;
         end if;
         if not Printable (B) then
            return False;
         end if;
      end loop;
      return True;
   end Format_Word;

   function In_Pool (Pool : Byte_Array; Rec : Record_Row) return Boolean is
     (Pool'First = 0 and then Fits (Pool'Length, Big (Rec.Value), Big (Rec.Extent)));

   function Number_Value (Rec : Record_Row) return U32 is (if Has (Rec.Form, Flag_Set) then 1 else Rec.Value);

   function Int_Value (Pool : Byte_Array; Rec : Record_Row) return Optional is
     (if Rec.Shape = Code (Number) then (True, Number_Value (Rec))
      elsif Rec.Shape = Code (Counted) then
        (if Rec.Extent = 0 then (True, 0)
         elsif Big (Rec.Value) < Pool'Length then (True, U32 (Pool (Big (Rec.Value))))
         else Unknown)
      else Unknown) with
     Pre => Pool'First = 0;

   function Is_Framed (C : U16) return Boolean is
     (Of_Class (C, Case_Structure) or else Of_Class (C, Disable_Structure) or else Of_Class (C, Event_Structure)
      or else Of_Class (C, Stacked_Sequence));

   function Rect_At (Pool : Byte_Array; At_Offset : Big) return Rect with
     Pre => Pool'First = 0 and then Fits (Pool'Length, At_Offset, Rect_Bytes)
   is
      function S16 (V : U16) return I32 is (if V < 2 ** 15 then I32 (V) else I32 (Big (V) - 2 ** 16));
   begin
      return (Top => S16 (Be16 (Pool, At_Offset)), Left => S16 (Be16 (Pool, At_Offset + 2)),
              Bottom => S16 (Be16 (Pool, At_Offset + 4)), Right => S16 (Be16 (Pool, At_Offset + 6)));
   end Rect_At;

   function Be64 (Pool : Byte_Array; At_Offset : Big) return U64 is
     (U64 (Be32 (Pool, At_Offset)) * 2 ** 32 + U64 (Be32 (Pool, At_Offset + Word_Bytes)))
   with Pre => Pool'First = 0 and then Fits (Pool'Length, At_Offset, F64_Bytes);

   procedure Opcode_Fact
     (Rec : Record_Row; At_Row : U32; Pool : Byte_Array; Kind : Heap_Kind; Class : U16; F : in out Facts_Row)
   with
     Pre => Pool'First = 0 and then In_Pool (Pool, Rec)
   is
      Id  : constant U8 := Id_Byte (Rec.Id);
      Op  : constant Big := Big (Rec.Value);
      Len : constant Big := Big (Rec.Extent);
   begin
      if Is_Op (Id, Symbol_Name_Op) then
         F.Seen (Foreign) := True;
      elsif Is_Op (Id, Path_Op) then
         F.Seen (Path_Evidence) := True;
      elsif Is_Op (Id, String_Table_Op) then
         F.Seen (Items) := True;
      elsif Is_Op (Id, Format_String_Op) and then not F.Seen (Numeric_Evidence) then
         F.Seen (Numeric_Evidence) := True;
         if Integer_Format (Pool, Op, Len) then
            F.Seen (Integer_Evidence) := True;
         end if;
      end if;
      if Is_Op (Id, String_Table_Op) then
         if F.String_Table = None then
            F.String_Table := At_Row;
         end if;
      elsif Kind = Diagram and then Of_Class (Class, Call_Library) then
         if Is_Op (Id, Symbol_Name_Op) and then F.Symbol = None and then Record_Text (Pool, Op, Len) then
            F.Symbol := At_Row;
         end if;
         if Is_Op (Id, Path_Op) and then F.Library = None and then Record_Path (Pool, Op, Len) then
            F.Library := At_Row;
         end if;
      end if;
   end Opcode_Fact;

   procedure Panel_Fact (Rec : Record_Row; Pool : Byte_Array; Class : U16; F : in out Facts_Row) with
     Pre => Pool'First = 0
    is
      V : U64;
   begin
      if Of_Attribute (Rec.Id, Con_Num) and then Of_Class (Class, Dco) then
         if not F.Con_Num.Known then
            F.Con_Num := Int_Value (Pool, Rec);
         end if;
      elsif (Of_Attribute (Rec.Id, Std_Num_Min) or else Of_Attribute (Rec.Id, Std_Num_Max))
        and then (Of_Class (Class, Numeric) or else Of_Class (Class, Enum_Ring))
      then
         if Rec.Shape /= Code (Counted) or else Rec.Extent /= F64_Bytes or else not In_Pool (Pool, Rec) then
            return;
         end if;
         V := Be64 (Pool, Big (Rec.Value));
         if Of_Attribute (Rec.Id, Std_Num_Min) then
            if not F.Std_Min.Known then
               F.Std_Min := (True, V);
            end if;
         elsif not F.Std_Max.Known then
            F.Std_Max := (True, V);
         end if;
      end if;
   end Panel_Fact;

   procedure Diagram_Fact (Rec : Record_Row; At_Row : U32; Pool : Byte_Array; Class : U16; F : in out Facts_Row) with
     Pre => Pool'First = 0
    is
      V : Optional;
   begin
      if Of_Attribute (Rec.Id, Term_Bounds) then
         if not F.Term_Bounds.Known and then Rec.Shape = Code (Counted) and then Rec.Extent = Rect_Bytes
           and then In_Pool (Pool, Rec)
         then
            F.Term_Bounds := (True, Rect_At (Pool, Big (Rec.Value)));
         end if;
      elsif Of_Attribute (Rec.Id, Term_Bmps) then
         if not F.Term_Bmp.Known then
            F.Term_Bmp := Int_Value (Pool, Rec);
         end if;
      elsif Of_Attribute (Rec.Id, Prim_Res_Id) then
         if Of_Class (Class, Primitive) and then not F.Prim_Res.Known and then Rec.Shape = Code (Number)
           and then Rec.Extent = Prim_Res_Bytes
         then
            F.Prim_Res := (True, Rec.Value);
         end if;
      elsif Of_Attribute (Rec.Id, Image_Res_Id) then
         if Of_Class (Class, Xnode) and then not F.Image_Id.Known and then Rec.Shape = Code (Number) then
            F.Image_Id := (True, Rec.Value);
         end if;
      elsif Of_Attribute (Rec.Id, D_Idx) then
         if not F.D_Idx.Known and then Is_Framed (Class) then
            F.D_Idx := Int_Value (Pool, Rec);
         end if;
      elsif Of_Attribute (Rec.Id, Wire_Table) then
         if Of_Class (Class, Signal) and then F.Wire_Table = None then
            F.Wire_Table := At_Row;
         end if;
      elsif Of_Attribute (Rec.Id, Select_Default_Case) then
         if Of_Class (Class, Case_Structure) and then not F.Select_Default.Known then
            F.Select_Default := Int_Value (Pool, Rec);
         end if;
      elsif Of_Attribute (Rec.Id, Last_Signal_Kind) then
         if Of_Class (Class, Signal) and then not F.Signal_Kind.Known then
            V := Int_Value (Pool, Rec);
            if V.Known and then V.Value <= Max_Signal_Kind then
               F.Signal_Kind := V;
            end if;
         end if;
      elsif Of_Attribute (Rec.Id, Format_Style) then
         if Of_Class (Class, Numeric_Display) and then F.Format_Style = 0 and then Rec.Shape = Code (Number)
           and then Format_Word (Rec)
         then
            F.Format_Style := Rec.Value;
         end if;
      elsif Of_Attribute (Rec.Id, Const_Value) then
         if Of_Class (Class, Constant_Node) and then F.Const_Value = None then
            F.Const_Value := At_Row;
         end if;
      end if;
   end Diagram_Fact;

   procedure Value_Fact
     (Rec     : Record_Row;
      At_Row  : U32;
      Owner   : Index;
      Pool    : Byte_Array;
      Class   : U16;
      Facts   : in out Facts_Array;
      S       : Scan_State)
   with
     Pre => Pool'First = 0 and then Facts'First = 0 and then Owner < Facts'Length
   is
      F : Facts_Row renames Facts (Owner);
      V : Optional;
   begin
      if Rec.Shape = Code (Counted) and then Has (Rec.Form, Opcode) then
         if In_Pool (Pool, Rec) then
            Opcode_Fact (Rec, At_Row, Pool, S.Kind, Class, F);
         end if;
         return;
      end if;
      if Of_Attribute (Rec.Id, Type_Desc_Index) then
         F.Has_Type_Desc := True;
      end if;
      if Big (S.Indexed) = Owner and then Of_Attribute (Rec.Id, Array_Element_Value) then
         V := Int_Value (Pool, Rec);
         if V.Known then
            F.First_Shown := V.Value;
         end if;
         return;
      end if;
      if S.Kind = Panel then
         Panel_Fact (Rec, Pool, Class, F);
      else
         Diagram_Fact (Rec, At_Row, Pool, Class, F);
      end if;
   end Value_Fact;

   function Owner_Of (Scopes : Graph_Scope_Array; S : Scan_State) return U32 is
     (if S.Depth = 0 then None else Scopes (S.Depth - 1).Owner)
   with Pre => Scopes'First = 0 and then S.Depth <= Scopes'Length;

   procedure Push (Scopes : in out Graph_Scope_Array; S : in out Scan_State; Item : Graph_Scope) with
     Pre  => Scopes'First = 0 and then S.Depth <= Scopes'Length,
     Post => S.Depth <= Scopes'Length and then S.Next = S.Next'Old and then S.Ranges = S.Ranges'Old
       and then S.Kind = S.Kind'Old
   is
   begin
      if S.Depth = Scopes'Length then
         S.Failed := True;
         return;
      end if;
      Scopes (S.Depth) := Item;
      S.Depth := S.Depth + 1;
   end Push;

   procedure Pop_Ended (Scopes : Graph_Scope_Array; S : in out Scan_State; At_Row : Big) with
     Pre  => Scopes'First = 0 and then S.Depth <= Scopes'Length,
     Post => S.Depth <= Scopes'Length and then S.Next = S.Next'Old and then S.Ranges = S.Ranges'Old
       and then S.Kind = S.Kind'Old
   is
   begin
      while S.Depth > 0 and then Big (Scopes (S.Depth - 1).Stop) <= At_Row loop
         pragma Loop_Invariant (S.Depth <= Scopes'Length and then S.Next = S.Next'Loop_Entry
                                and then S.Ranges = S.Ranges'Loop_Entry and then S.Kind = S.Kind'Loop_Entry);
         pragma Loop_Variant (Decreases => S.Depth);
         if Scopes (S.Depth - 1).Capture then
            S.Capture := None;
         end if;
         if Scopes (S.Depth - 1).Array_Index then
            S.Indexed := None;
         end if;
         S.Depth := S.Depth - 1;
      end loop;
   end Pop_Ended;

   procedure Open_List
     (Rec     : Record_Row;
      At_Row  : U32;
      Owner   : U32;
      Objects : Object_Row_Array;
      Facts   : in out Facts_Array;
      Scopes  : in out Graph_Scope_Array;
      S       : in out Scan_State)
   with
     Pre  => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Scopes'First = 0 and then S.Depth <= Scopes'Length,
     Post => S.Depth <= Scopes'Length and then S.Next = S.Next'Old and then S.Ranges = S.Ranges'Old
       and then S.Kind = S.Kind'Old
   is
      Id         : constant U8 := Id_Byte (Rec.Id);
      Valid      : constant Boolean := Owner /= None and then Big (Owner) < Objects'Length;
      Captures   : Boolean := False;
      Opens_List : Boolean := False;
   begin
      if Valid and then S.Capture = None and then S.Kind = Diagram
        and then Of_Class (Objects (Big (Owner)).Class_Code, Case_Structure)
      then
         if Of_Group (Id, Selector_Ranges) or else Of_Group (Id, Selector_Ranges_Alt) then
            if Facts (Big (Owner)).Selector_Ranges = None then
               Facts (Big (Owner)).Selector_Ranges := At_Row;
            end if;
            Captures := True;
         elsif Of_Group (Id, Selector_Strings) then
            if Facts (Big (Owner)).Selector_Strings = None then
               Facts (Big (Owner)).Selector_Strings := At_Row;
            end if;
            Captures := True;
         end if;
      end if;
      if Captures then
         S.Capture := Owner;
      end if;
      if Valid and then S.Indexed = None and then S.Kind = Diagram and then Of_Group (Id, Array_Index)
        and then Of_Class (Objects (Big (Owner)).Class_Code, Array_Control)
      then
         Opens_List := True;
         S.Indexed := Owner;
      end if;
      Push (Scopes, S, (Stop => Rec.Scope_End, Owner => Owner, Capture => Captures, Array_Index => Opens_List));
   end Open_List;

   procedure Visit
     (Rec     : Record_Row;
      At_Row  : U32;
      Pool    : Byte_Array;
      Objects : Object_Row_Array;
      Facts   : in out Facts_Array;
      Scopes  : in out Graph_Scope_Array;
      S       : in out Scan_State)
   with
     Pre  => Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Scopes'First = 0 and then S.Depth <= Scopes'Length,
     Post => S.Depth <= Scopes'Length and then S.Next >= S.Next'Old and then S.Ranges = S.Ranges'Old
       and then S.Kind = S.Kind'Old
   is
      Owner : constant U32 := Owner_Of (Scopes, S);
      Row   : U32;
   begin
      if Rec.Shape = Code (Object) then
         if S.Next = Length'Last then
            S.Failed := True;
            return;
         end if;
         Row := U32 (S.Next);
         S.Next := S.Next + 1;
         Push (Scopes, S, (Stop => Rec.Scope_End, Owner => Row, Capture => False, Array_Index => False));
      elsif Rec.Shape = Code (List) then
         Open_List (Rec, At_Row, Owner, Objects, Facts, Scopes, S);
      elsif (Rec.Shape = Code (Number) or else Rec.Shape = Code (Counted)) and then Owner /= None
        and then Big (Owner) < Objects'Length and then Owner /= S.Capture
      then
         Value_Fact (Rec, At_Row, Big (Owner), Pool, Objects (Big (Owner)).Class_Code, Facts, S);
      end if;
   end Visit;

   procedure Scan_Heap
     (Records : Record_Array;
      Pool    : Byte_Array;
      First   : U32;
      Count   : U32;
      Objects : Object_Row_Array;
      Facts   : in out Facts_Array;
      Scopes  : in out Graph_Scope_Array;
      S       : in out Scan_State)
   is
      Last : constant Big := Big (First) + Big (Count);
      I    : Big := Big (First);
   begin
      S.Depth := 0;
      S.Capture := None;
      S.Indexed := None;
      if Last > Records'Length then
         S.Failed := True;
         return;
      end if;
      loop
         pragma Loop_Invariant (I in Big (First) .. Last and then S.Depth <= Scopes'Length
                                and then S.Next >= S.Next'Loop_Entry and then S.Ranges = S.Ranges'Loop_Entry
                                and then S.Kind = S.Kind'Loop_Entry);
         pragma Loop_Variant (Increases => I);
         Pop_Ended (Scopes, S, I);
         exit when I = Last;
         Visit (Records (I), U32 (I), Pool, Objects, Facts, Scopes, S);
         I := I + 1;
      end loop;
   end Scan_Heap;

end Lw.Graph_Facts;
