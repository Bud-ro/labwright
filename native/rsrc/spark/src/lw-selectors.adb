with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Graph_Ids;   use Lw.Graph_Ids;

package body Lw.Selectors is

   Max_Nesting : constant := 64;
   Entry_Depth : constant := 2;
   Byte_Limit : constant := 16#ff#;

   subtype Nesting is Big range 1 .. Max_Nesting + 1;

   type Close_Stack is array (Big range 0 .. Max_Nesting - 1) of U32;

   function Signed_At (Value : U32; Width : U32) return I32 is
     (case Width is
        when 1 => (if Value mod 2 ** 8 < 2 ** 7 then I32 (Value mod 2 ** 8) else I32 (Big (Value mod 2 ** 8) - 2 ** 8)),
        when 2 => (if Value mod 2 ** 16 < 2 ** 15 then I32 (Value mod 2 ** 16)
                   else I32 (Big (Value mod 2 ** 16) - 2 ** 16)),
        when 3 => (if Value mod 2 ** 24 < 2 ** 23 then I32 (Value mod 2 ** 24)
                   else I32 (Big (Value mod 2 ** 24) - 2 ** 24)),
        when others => (if Value < 2 ** 31 then I32 (Value) else I32 (Big (Value) - 2 ** 32)));

   function List_End (Records : Record_Array; List : Index) return Big is
     (Big'Min (Big (Records (List).Scope_End), Records'Length))
   with
     Pre  => Records'First = 0 and then List < Records'Length,
     Post => List_End'Result <= Records'Length;

   function Skip_To (Stop : Length; I : Index) return Big is (if Stop > I then Stop else I + 1) with
     Post => Skip_To'Result > I;

   procedure Append (Sel : in out Selector_Array; Count : in out Length; Cur : Selector; Failed : in out Boolean) with
     Pre  => Sel'First = 0 and then Count <= Sel'Length,
     Post => Count <= Sel'Length and then Count >= Count'Old
   is
   begin
      if Count = Sel'Length then
         Failed := True;
         return;
      end if;
      Sel (Count) := Cur;
      Count := Count + 1;
   end Append;

   procedure Set_Field (Rec : Record_Row; Cur : in out Selector) is
      V : constant U32 := (if Has (Rec.Form, Flag_Set) then 1 else Rec.Value);
   begin
      if Of_Attribute (Rec.Id, Range_Low) then
         Cur.Low := Signed_At (V, Rec.Extent);
      elsif Of_Attribute (Rec.Id, Range_High) then
         Cur.High := Signed_At (V, Rec.Extent);
      elsif Of_Attribute (Rec.Id, Range_Low_Bound) then
         Cur.Low_Bound := V;
      elsif Of_Attribute (Rec.Id, Range_High_Bound) then
         Cur.High_Bound := V;
      elsif Of_Attribute (Rec.Id, Range_Frame) then
         Cur.Frame := V;
      end if;
   end Set_Field;

   procedure Read_Selectors
     (Records : Record_Array;
      List    : Index;
      Sel     : in out Selector_Array;
      Count   : out Length;
      Failed  : in out Boolean)
   is
      Stop   : constant Big := List_End (Records, List);
      Depth  : Nesting := 1;
      Closes : Close_Stack := [others => 0];
      Open   : Boolean := False;
      Cur    : Selector := No_Selector;
      I      : Big := List + 1;
      Rec    : Record_Row;
   begin
      Count := 0;
      while I < Stop loop
         pragma Loop_Invariant (I in List + 1 .. Stop - 1 and then Count <= Sel'Length);
         pragma Loop_Variant (Increases => I);
         while Depth > 1 and then Big (Closes (Depth - 2)) <= I loop
            pragma Loop_Invariant (Count <= Sel'Length);
            pragma Loop_Variant (Decreases => Depth);
            Depth := Depth - 1;
            if Open and then Depth = 1 then
               Append (Sel, Count, Cur, Failed);
               Open := False;
            end if;
         end loop;
         Rec := Records (I);
         if Rec.Shape = Code (Object) then
            I := Skip_To (Big (Rec.Scope_End), I);
         else
            if Rec.Shape = Code (Lw.Heap_Format.List) then
               if Depth - 1 < Max_Nesting then
                  Closes (Depth - 1) := Rec.Scope_End;
                  Depth := Depth + 1;
                  if Of_Group (Id_Byte (Rec.Id), Entry_List) and then Depth = Entry_Depth then
                     Open := True;
                     Cur := No_Selector;
                  end if;
               end if;
            elsif Rec.Shape = Code (Number) and then Open then
               Set_Field (Rec, Cur);
            end if;
            I := I + 1;
         end if;
      end loop;
      while Depth > 1 loop
         pragma Loop_Invariant (Count <= Sel'Length);
         pragma Loop_Variant (Decreases => Depth);
         Depth := Depth - 1;
         if Open and then Depth = 1 then
            Append (Sel, Count, Cur, Failed);
            Open := False;
         end if;
      end loop;
   end Read_Selectors;

   procedure Read_Strings
     (Records : Record_Array;
      List    : Index;
      Strings : in out Pool_String_Array;
      Count   : out Length;
      Failed  : in out Boolean)
   is
      Stop : constant Big := List_End (Records, List);
      I    : Big := List + 1;
      Rec  : Record_Row;
      Item : Pool_String;
      Take : Boolean;
   begin
      Count := 0;
      while I < Stop loop
         pragma Loop_Invariant (I in List + 1 .. Stop - 1 and then Count <= Strings'Length);
         pragma Loop_Variant (Increases => I);
         Rec := Records (I);
         Take := False;
         Item := (Text => Empty, Packed => 0, Is_Span => False);
         if Rec.Shape = Code (Object) then
            I := Skip_To (Big (Rec.Scope_End), I);
         else
            if Rec.Shape = Code (Counted) then
               if Has (Rec.Form, Opcode) and then not Has (Rec.Form, Long_Length)
                 and then Big (Rec.Extent) + Counted_Head <= Byte_Limit
               then
                  Take := True;
                  Item := (Text => (First => Rec.Value, Len => Rec.Extent), Packed => 0, Is_Span => True);
               end if;
            elsif Rec.Shape = Code (Number) then
               Take := True;
               Item := (Text => Empty, Packed => (if Has (Rec.Form, Flag_Set) then 1 else Rec.Value), Is_Span => False);
            end if;
            if Take then
               if Count = Strings'Length then
                  Failed := True;
               else
                  Strings (Count) := Item;
                  Count := Count + 1;
               end if;
            end if;
            I := I + 1;
         end if;
      end loop;
   end Read_Strings;

end Lw.Selectors;
