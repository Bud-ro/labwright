with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Heap_Spec;
with Lw.Heap_Frame_Lemmas;  use Lw.Heap_Frame_Lemmas;
with Lw.Heap_Frame_State;   use Lw.Heap_Frame_State;

package body Lw.Heap_Frame is

   package Spec renames Lw.Heap_Spec;

   type Outcome is record
      Stopped : Boolean;
      Reason  : Fault_Reason;
   end record;

   Going : constant Outcome := (Stopped => False, Reason => Heap_Truncated);

   function Stop (Reason : Fault_Reason) return Outcome is ((Stopped => True, Reason => Reason));

   function Heads (Content : Byte_Array; P : Big; Id : U16) return Boolean is
     (Content'First = 0 and then Fits (Content'Length, P, Pair_Len) and then Id = Id_Of (Content (P), Content (P + 1)))
   with Ghost;

   procedure Read_Oid
     (Content : Byte_Array; Q : Big; Value : out U32; Wide : out Boolean; Len : out Big; Result : out Outcome)
   with
     Pre  => Content'First = 0 and then Q >= 0 and then Q <= Content'Length + Object_Oid_At + 1,
     Post => (if not Result.Stopped then
                Len = Oid_Len (Wide) and then Fits (Content'Length, Q, Len)
                and then Spec.Oid_Encodes (Value, Wide, Content, Q)
                and then (Wide or else Value < Narrow_Limit))
   is
   begin
      Value := 0;
      Wide := False;
      Len := 0;
      Result := Going;
      if Q > Content'Length - Narrow_Oid_Len then
         Result := Stop (Heap_Truncated);
         return;
      end if;
      if Content (Q) < Wide_Bit then
         Value := U32 (Be16 (Content, Q));
         Len := Narrow_Oid_Len;
         return;
      end if;
      if Q > Content'Length - Wide_Oid_Len then
         Result := Stop (Heap_Truncated);
         return;
      end if;
      if Content (Q) /= Wide_Escape_First or else Content (Q + 1) /= Wide_Escape_Second then
         Result := Stop (Heap_Wide_Escape);
         return;
      end if;
      Value := Be32 (Content, Q + Wide_Escape_Len);
      Wide := True;
      Len := Wide_Oid_Len;
   end Read_Oid;

   function Wide_Form (Wide : Boolean; Value : U32) return U8 is
     (With_Bit (0, Wide_Oid, Wide and then Value < Narrow_Limit))
   with Post => (if Wide or else Value < Narrow_Limit then Is_Wide (Value, Wide_Form'Result) = Wide)
       and then Wide_Form'Result in 0 | Bit (Wide_Oid) and then not Has (Wide_Form'Result, Unclosed);

   function Number_Value (Content : Byte_Array; At_Offset : Big; Width : Big) return U32 is
     (case Width is
        when 1 => U32 (Content (At_Offset)),
        when 2 => U32 (Be16 (Content, At_Offset)),
        when 3 => U32 (Content (At_Offset)) * U16_Modulus + U32 (Be16 (Content, At_Offset + 1)),
        when 4 => Be32 (Content, At_Offset),
        when others => 0)
   with
     Pre  => Content'First = 0 and then Width in 0 .. Max_Number_Width and then Fits (Content'Length, At_Offset, Width),
     Post => Spec.Value_Encodes (Number_Value'Result, U32 (Width), Content, At_Offset);

   procedure Frame_Number
     (Content : Byte_Array; P : Big; Id : U16; End_Row : U32; High : Nibble; Rec : out Record_Row; Len : out Big; Result : out Outcome)
   with
     Pre  => Content'First = 0 and then P >= 0 and then P <= U32_Last and then Known_Width (High)
       and then Heads (Content, P, Id)
       and then U8 (High) * Nibble_Modulus + (Content (P) and Page_Mask) + Attribute_Low_First = Content (P),
     Post => Rec.Shape = Code (Number)
       and then (if not Result.Stopped then
                   Len = Pair_Len + Big (Rec.Extent) and then Fits (Content'Length, P, Len)
                   and then Spec.Number_Encodes (Rec, Content, P))
   is
      Width : constant Big := Width_Of (High);
   begin
      Rec := (Scope_End => End_Row, Id => Id, Shape => Code (Number), Form => 0, Value => 0, Extent => 0);
      Len := 0;
      Result := Going;
      if P > Content'Length - Pair_Len - Width then
         Result := Stop (Heap_Truncated);
         return;
      end if;
      Rec.Form := With_Bit (0, Flag_Set, High = Set_Nibble);
      Rec.Value := (if High = Set_Nibble then Flag_Set_Value else Number_Value (Content, P + Pair_Len, Width));
      Rec.Extent := U32 (Width);
      Len := Pair_Len + Width;
   end Frame_Number;
   procedure Frame_Counted
     (Content  : Byte_Array;
      P        : Big;
      Id       : U16;
      End_Row  : U32;
      Pool     : in out Byte_Array;
      Pool_Len : in out Length;
      Rec      : out Record_Row;
      Len      : out Big;
      Result   : out Outcome;
      State    : in out Status)
   with
     Pre  => Content'First = 0 and then Pool'First = 0 and then Pool_Len <= Pool'Length and then P >= 0
       and then P < Content'Length and then Heads (Content, P, Id)
       and then (Content (P) and Page_Mask) <= Max_Number_Page
       and then Content (P) = Counted_Opcode + (Content (P) and Page_Mask),
     Post => Pool_Len <= Pool'Length and then Rec.Shape = Code (Counted) and then Pool_Len >= Pool_Len'Old
       and then (for all X in 0 .. Pool_Len'Old - 1 => Pool (X) = Pool'Old (X))
      
       and then (if not Result.Stopped and then State = Ok then Big (Rec.Value) + Big (Rec.Extent) <= Pool_Len)
       and then (if not Result.Stopped and then State = Ok then
                   Len = Spec.Counted_Head_Len (Rec) + Big (Rec.Extent) and then Fits (Content'Length, P, Len)
                   and then Spec.Counted_Encodes (Rec, Pool, Content, P))
   is
      Lead    : constant U8 := Content (P);
      Width   : Length_Width;
      Head    : Big;
      Payload : Big;
      Long    : Boolean;
      Held    : Span;
   begin
      Rec := (Scope_End => End_Row, Id => Id, Shape => Code (Counted), Form => 0, Value => 0, Extent => 0);
      Len := 0;
      Result := Going;
      if P > Content'Length - Counted_Head then
         Result := Stop (Heap_Truncated);
         return;
      end if;
      Width := Width_Of_Marker (Content (P + Counted_Len_At));
      Head := Counted_Head + Width_Bytes (Width);
      if P > Content'Length - Head then
         Result := Stop (Heap_Truncated);
         return;
      end if;
      Payload :=
        (case Width is
           when Byte_Width => Big (Content (P + Counted_Len_At)),
           when Half_Width => Big (Be16 (Content, P + Counted_Head)),
           when Word_Width => Big (Be32 (Content, P + Counted_Head)));
      Long := Width /= Needed_Width (Payload);
      if Written_Width (Payload, Long) /= Width then
         Result := Stop (Heap_Length_Width);
         return;
      end if;
      if P + Head > Content'Length - Payload then
         Result := Stop (Heap_Truncated);
         return;
      end if;
      Add_Bytes (Pool, Pool_Len, Content, P + Head, Payload, Held, State);
      Rec.Form := With_Bit (With_Bit (0, Long_Length, Long), Opcode, Lead = Counted_Opcode);
      Rec.Value := Held.First;
      Rec.Extent := Held.Len;
      Len := Head + Payload;
      if State = Ok then
         pragma Assert (Has (Rec.Form, Long_Length) = Long);
         pragma Assert (Page_Of (Id) = (Lead and Page_Mask));
         pragma Assert (Spec.Length_Width_Of (Rec) = Width);
         pragma Assert (Spec.Counted_Head_Len (Rec) = Head);
         pragma Assert (Spec.Count_Encodes (Rec, Content, P));
         pragma Assert (Same (Content, P + Head, Pool, Big (Rec.Value), Big (Rec.Extent)));
         pragma Assert (Spec.Payload_Encodes (Rec, Pool, Content, P));
      end if;
   end Frame_Counted;

   procedure Frame_Reference
     (Content : Byte_Array; P : Big; Id : U16; End_Row : U32; Rec : out Record_Row; Len : out Big; Result : out Outcome)
   with
     Pre  => Content'First = 0 and then P >= 0 and then P <= U32_Last and then Heads (Content, P, Id)
       and then Fits (Content'Length, P, List_Items_At)
       and then Content (P) = (Reference_First or (Content (P) and Page_Mask))
       and then Content (P + List_Count_At) = Reference_Items and then Content (P + List_Tag_At) = Oid_Tag,
     Post => Rec.Shape = Code (Reference)
       and then (if not Result.Stopped then
                   Len = Spec.Oid_Record_Size (Rec, Reference_Oid_At) and then Fits (Content'Length, P, Len)
                   and then Spec.Reference_Encodes (Rec, Content, P))
   is
      Value  : U32;
      Wide   : Boolean;
      Width  : Big;
   begin
      Rec := (Scope_End => End_Row, Id => Id, Shape => Code (Reference), Form => 0, Value => 0, Extent => 0);
      Len := 0;
      Read_Oid (Content, P + Reference_Oid_At, Value, Wide, Width, Result);
      if Result.Stopped then
         return;
      end if;
      Rec.Form := Wide_Form (Wide, Value);
      Rec.Value := Value;
      Len := Reference_Oid_At + Width;
   end Frame_Reference;

   procedure Lemma_Items_Frame
     (Old_Items : Item_Array; New_Items : Item_Array; First : Big; Count : Big; B : Byte_Array; At_Offset : Big)
   with
     Ghost,
     Always_Terminates,
     Pre  => Old_Items'First = 0 and then New_Items'First = 0 and then B'First = 0 and then First >= 0
       and then Count in 0 .. Spec.Max_Items and then First + Count <= Old_Items'Length
       and then First + Count <= New_Items'Length and then At_Offset in 0 .. 2 * U32_Last
       and then (for all J in First .. First + Count - 1 => New_Items (J) = Old_Items (J)),
     Post => Spec.Items_Size (New_Items, First, Count) = Spec.Items_Size (Old_Items, First, Count)
       and then Spec.Items_Encode (New_Items, First, Count, B, At_Offset)
         = Spec.Items_Encode (Old_Items, First, Count, B, At_Offset),
     Subprogram_Variant => (Decreases => Count)
   is
   begin
      if Count > 0 then
         Lemma_Items_Frame (Old_Items, New_Items, First, Count - 1, B, At_Offset);
      end if;
   end Lemma_Items_Frame;

   procedure Put_Item
     (Items : in out Item_Array; First : Big; Count : Big; Item : Item_Row; B : Byte_Array; Start : Big)
   with
     Pre  => Items'First = 0 and then B'First = 0 and then First >= 0 and then Count in 0 .. Spec.Max_Items - 1
       and then First + Count < Items'Length
       and then Start in 0 .. 2 * U32_Last,
     Post => Items (First + Count) = Item
       and then (for all J in Items'Range => (if J /= First + Count then Items (J) = Items'Old (J)))
       and then Spec.Items_Size (Items, First, Count) = Spec.Items_Size (Items'Old, First, Count)
       and then Spec.Items_Encode (Items, First, Count, B, Start) = Spec.Items_Encode (Items'Old, First, Count, B, Start)
   is
      Before : constant Item_Array := Items with Ghost;
   begin
      Items (First + Count) := Item;
      Lemma_Items_Frame (Before, Items, First, Count, B, Start);
   end Put_Item;

   procedure Short_Items
     (Content : Byte_Array; P : Big; N : Big; Items : in out Item_Array; Item_Count : in out Length)
   with
     Pre  => Content'First = 0 and then Items'First = 0 and then Item_Count <= Items'Length
       and then N in 0 .. Items'Length - Item_Count and then P >= 0
       and then P + List_Items_At + Short_Item_Len * N <= Content'Length,
     Post => Item_Count = Item_Count'Old + N
       and then (for all X in 0 .. Item_Count'Old - 1 => Items (X) = Items'Old (X))
       and then (for all J in 0 .. N - 1 =>
                   Be16 (Content, P + List_Items_At + Short_Item_Len * J)
                   = U16 (Items (Item_Count'Old + J).Value mod U16_Modulus))
   is
      First       : constant Length := Item_Count;
      Entry_Items : constant Item_Array := Items with Ghost;
   begin
      for I in 0 .. N - 1 loop
         Items (Item_Count) :=
           (Value => U32 (Be16 (Content, P + List_Items_At + I * Short_Item_Len)), Kind => Code (Number_Item));
         Item_Count := Item_Count + 1;
         pragma Loop_Invariant (Item_Count = First + I + 1);
         pragma Loop_Invariant (for all X in 0 .. First - 1 => Items (X) = Entry_Items (X));
         pragma Loop_Invariant
           (for all J in 0 .. I =>
              Be16 (Content, P + List_Items_At + Short_Item_Len * J) = U16 (Items (First + J).Value mod U16_Modulus));
      end loop;
   end Short_Items;

   procedure Long_Items
     (Content    : Byte_Array;
      P          : Big;
      N          : Big;
      Items      : in out Item_Array;
      Item_Count : in out Length;
      Len        : out Big;
      Result     : out Outcome)
   with
     Pre  => Content'First = 0 and then Items'First = 0 and then Item_Count <= Items'Length
       and then N in 0 .. Spec.Max_Items and then N <= Items'Length - Item_Count
       and then P >= 0 and then P <= U32_Last and then Fits (Content'Length, P, List_Items_At),
     Post => (for all X in 0 .. Item_Count'Old - 1 => Items (X) = Items'Old (X))
       and then (if Result.Stopped then Item_Count = Item_Count'Old
                 else
                   Item_Count = Item_Count'Old + N
                   and then Len = List_Tag_At + Spec.Items_Size (Items, Item_Count'Old, N)
                   and then Fits (Content'Length, P, Len)
                   and then Spec.Items_Encode (Items, Item_Count'Old, N, Content, P + List_Tag_At))
   is
      First       : constant Length := Item_Count;
      Entry_Items : constant Item_Array := Items with Ghost;
      Value       : U32;
      Wide        : Boolean;
      Width       : Big;
      Pos         : Big;
      Tag         : U8;
   begin
      Len := 0;
      Result := Going;
      Pos := P + List_Tag_At;
      for I in 0 .. N - 1 loop
         if Pos >= Content'Length then
            Item_Count := First;
            Result := Stop (Heap_Truncated);
            return;
         end if;
         Tag := Content (Pos);
         if Tag = Oid_Tag then
            Read_Oid (Content, Pos + 1, Value, Wide, Width, Result);
            if Result.Stopped then
               Item_Count := First;
               return;
            end if;
         elsif Tag = Number_Tag or else Tag = Number_Fa_Tag then
            if Pos > Content'Length - Long_Item_Len then
               Item_Count := First;
               Result := Stop (Heap_Truncated);
               return;
            end if;
            Value := U32 (Be16 (Content, Pos + 1));
            Wide := False;
            Width := Long_Item_Len - 1;
         else
            Item_Count := First;
            Result := Stop (Heap_Item_Tag);
            return;
         end if;
         Put_Item
           (Items, First, I,
            (Value => Value,
             Kind  =>
               Code
                 (if Tag = Number_Tag then Number_Item
                  elsif Tag = Number_Fa_Tag then Number_Fa_Item
                  elsif Wide then Wide_Oid_Item
                  else Oid_Item)),
            Content, P + List_Tag_At);
         pragma Assert (Spec.Item_Encodes (Items (Item_Count), Content, Pos));
         Pos := Pos + 1 + Width;
         Item_Count := Item_Count + 1;
         pragma Loop_Invariant (Item_Count = First + I + 1 and then Pos > P and then Pos <= Content'Length);
         pragma Loop_Invariant (not Result.Stopped);
         pragma Loop_Invariant (for all X in 0 .. First - 1 => Items (X) = Entry_Items (X));
         pragma Loop_Invariant (Pos = P + List_Tag_At + Spec.Items_Size (Items, First, I + 1));
         pragma Loop_Invariant (Spec.Items_Encode (Items, First, I + 1, Content, P + List_Tag_At));
      end loop;
      Len := Pos - P;
   end Long_Items;

   procedure Frame_Object
     (Content : Byte_Array;
      P       : Big;
      Id      : U16;
      End_Row : U32;
      Rec     : out Record_Row;
      Len     : out Big;
      Result  : out Outcome)
   with
     Pre  => Content'First = 0 and then P >= 0 and then P <= U32_Last and then Fits (Content'Length, P, Object_Oid_At)
       and then Heads (Content, P, Id) and then Content (P) = (Open_First or (Content (P) and Page_Mask))
       and then Content (P + List_Count_At) = Object_Items and then Content (P + List_Tag_At) = Number_Tag
       and then Content (P + Object_Oid_Tag_At) = Oid_Tag,
     Post => Rec.Shape = Code (Object)
       and then (if not Result.Stopped then
                   Fits (Content'Length, P, Len) and then Len = Spec.Oid_Record_Size (Rec, Object_Oid_At)
                   and then Spec.Object_Encodes (Rec, Content, P))
   is
      Value : U32;
      Wide  : Boolean;
      Width : Big;
   begin
      Rec := (Scope_End => End_Row, Id => Id, Shape => Code (Object), Form => 0, Value => 0, Extent => 0);
      Len := 0;
      Read_Oid (Content, P + Object_Oid_At, Value, Wide, Width, Result);
      if Result.Stopped then
         return;
      end if;
      Rec :=
        (Scope_End => End_Row,
         Id        => Id,
         Shape     => Code (Object),
         Form      => Wide_Form (Wide, Value),
         Value     => Value,
         Extent    => U32 (Be16 (Content, P + Object_Class_At)));
      Len := Object_Oid_At + Width;
      pragma Assert (Len = Spec.Oid_Record_Size (Rec, Object_Oid_At));
      pragma Assert (Spec.Object_Encodes (Rec, Content, P));
      pragma Assert (Fits (Content'Length, P, Len));
   end Frame_Object;

   procedure Frame_Items
     (Content    : Byte_Array;
      P          : Big;
      Id         : U16;
      End_Row    : U32;
      Items      : in out Item_Array;
      Item_Count : in out Length;
      Rec        : out Record_Row;
      Len        : out Big;
      Result     : out Outcome;
      State      : in out Status)
   with
     Pre  => Content'First = 0 and then Items'First = 0 and then Item_Count <= Items'Length and then P >= 0
       and then P <= U32_Last
       and then Fits (Content'Length, P, List_Items_At) and then Heads (Content, P, Id)
       and then Content (P) = (Open_First or (Content (P) and Page_Mask)),
     Post => Item_Count <= Items'Length and then Item_Count >= Item_Count'Old
       and then (for all X in 0 .. Item_Count'Old - 1 => Items (X) = Items'Old (X))
       and then Rec.Shape = Code (List)
       and then (if not Result.Stopped and then State = Ok then
                   Big (Rec.Value) + Big (Rec.Extent) <= Item_Count
                   and then Fits (Content'Length, P, Len)
                   and then Spec.List_Fits (Rec, Items)
                   and then Len = Spec.List_Size (Rec, Items)
                   and then Spec.List_Encodes (Rec, Items, Content, P))
   is
      N           : constant Big := Big (Content (P + List_Count_At));
      First_Tag   : constant U8 := Content (P + List_Tag_At);
      First       : constant Length := Item_Count;
      Entry_Items : constant Item_Array := Items with Ghost;
   begin
      Rec := (Scope_End => End_Row, Id => Id, Shape => Code (List), Form => 0, Value => 0, Extent => 0);
      Len := 0;
      Result := Going;
      if N > Items'Length - Item_Count then
         State := No_Room;
         return;
      end if;
      Rec.Value := U32 (First);
      Rec.Extent := U32 (N);
      if First_Tag = Short_Tag then
         if P + List_Items_At + Short_Item_Len * N > Content'Length then
            Result := Stop (Heap_Truncated);
            return;
         end if;
         Short_Items (Content, P, N, Items, Item_Count);
         Rec.Form := With_Bit (0, Short_List, True);
         Len := List_Items_At + Short_Item_Len * N;
         pragma Assert (Has (Rec.Form, Short_List));
         pragma Assert (Spec.List_Fits (Rec, Items));
         pragma Assert (Len = Spec.List_Size (Rec, Items));
         pragma Assert (Spec.Short_Items_Encode (Rec, Items, Content, P));
         pragma Assert (for all X in 0 .. First - 1 => Items (X) = Entry_Items (X));
         pragma Assert (Big (Rec.Value) + Big (Rec.Extent) <= Item_Count);
         pragma Assert (Spec.List_Encodes (Rec, Items, Content, P));
         pragma Assert (Fits (Content'Length, P, Len));
         return;
      end if;
      Long_Items (Content, P, N, Items, Item_Count, Len, Result);
      if Result.Stopped then
         return;
      end if;
      pragma Assert (not Has (Rec.Form, Short_List));
      pragma Assert (Big (Rec.Value) = First and then Big (Rec.Extent) = N);
      pragma Assert (Spec.Items_Encode (Items, Big (Rec.Value), Big (Rec.Extent), Content, P + List_Tag_At));
      pragma Assert (Spec.List_Fits (Rec, Items));
      pragma Assert (Len = Spec.List_Size (Rec, Items));
      pragma Assert (for all X in 0 .. First - 1 => Items (X) = Entry_Items (X));
      pragma Assert (Big (Rec.Value) + Big (Rec.Extent) <= Item_Count);
      pragma Assert (Spec.List_Encodes (Rec, Items, Content, P));
      pragma Assert (Fits (Content'Length, P, Len));
   end Frame_Items;

   procedure Frame_List
     (Content    : Byte_Array;
      P          : Big;
      Id         : U16;
      End_Row    : U32;
      Items      : in out Item_Array;
      Item_Count : in out Length;
      Rec        : out Record_Row;
      Len        : out Big;
      Result     : out Outcome;
      State      : in out Status)
   with
     Pre  => Content'First = 0 and then Items'First = 0 and then Item_Count <= Items'Length and then P >= 0
       and then P <= U32_Last
       and then Fits (Content'Length, P, List_Items_At) and then Heads (Content, P, Id)
       and then Content (P) = (Open_First or (Content (P) and Page_Mask)),
     Post => Item_Count <= Items'Length and then Item_Count >= Item_Count'Old
       and then (for all X in 0 .. Item_Count'Old - 1 => Items (X) = Items'Old (X))
      
       and then (if Rec.Shape = Code (List) and then not Result.Stopped and then State = Ok then
                   Big (Rec.Value) + Big (Rec.Extent) <= Item_Count)
       and then (Rec.Shape = Code (Object) or else Rec.Shape = Code (List))
       and then (if not Result.Stopped and then State = Ok then
                   Fits (Content'Length, P, Len)
                   and then (if Rec.Shape = Code (Object) then
                               Len = Spec.Oid_Record_Size (Rec, Object_Oid_At)
                               and then Spec.Object_Encodes (Rec, Content, P)
                             else
                               Spec.List_Fits (Rec, Items)
                               and then Len = Spec.List_Size (Rec, Items)
                               and then Spec.List_Encodes (Rec, Items, Content, P)))
   is
   begin
      if Content (P + List_Count_At) = Object_Items and then Content (P + List_Tag_At) = Number_Tag
        and then P + Object_Oid_At <= Content'Length and then Content (P + Object_Oid_Tag_At) = Oid_Tag
      then
         Frame_Object (Content, P, Id, End_Row, Rec, Len, Result);
      else
         Frame_Items (Content, P, Id, End_Row, Items, Item_Count, Rec, Len, Result, State);
      end if;
   end Frame_List;

   procedure Close
     (Content      : Byte_Array;
      P            : Big;
      Records      : in out Record_Array;
      Record_Count : Length;
      Scopes       : U32_Array;
      Scope_Count  : in out Length;
      Result       : out Outcome)
   with
     Pre  => Content'First = 0 and then Records'First = 0 and then Scopes'First = 0
       and then Fits (Content'Length, P, Pair_Len) and then Record_Count <= Records'Length
       and then Scope_Count <= Scopes'Length,
     Post => Scope_Count <= Scopes'Length
       and then (if Result.Stopped then Records = Records'Old and then Scope_Count = Scope_Count'Old
                 else
                   Scope_Count = Scope_Count'Old - 1 and then Scope_Count < Scopes'Length
                   and then Big (Scopes (Scope_Count)) < Record_Count
                   and then Records (Big (Scopes (Scope_Count))).Scope_End = U32 (Record_Count)
                   and then Big (Records (Big (Scopes (Scope_Count))).Scope_End) = Record_Count
                   and then Same_Fields (Records (Big (Scopes (Scope_Count))), Records'Old (Big (Scopes (Scope_Count))))
                   and then Records (Big (Scopes (Scope_Count))).Form = Records'Old (Big (Scopes (Scope_Count))).Form
                   and then (for all X in Records'Range =>
                               (if X /= Big (Scopes (Scope_Count)) then Records (X) = Records'Old (X)))
                   and then Spec.Close_Encodes (Records (Big (Scopes (Scope_Count))), Content, P))
   is
      Lead    : constant U8 := Content (P);
      Id_Low  : constant U8 := Content (P + 1);
      Top     : Big;
   begin
      Result := Going;
      if Scope_Count = 0 then
         Result := Stop (Heap_Close_Unopened);
         return;
      end if;
      Top := Big (Scopes (Scope_Count - 1));
      if Top >= Record_Count then
         Result := Stop (Heap_Close_Unopened);
         return;
      end if;
      if Lead /= (Close_First or Page_Of (Records (Top).Id)) or else Id_Low /= Id_Byte (Records (Top).Id) then
         Result := Stop (Heap_Close_Mismatch);
         return;
      end if;
      Records (Top).Scope_End := U32 (Record_Count);
      Scope_Count := Scope_Count - 1;
   end Close;

   procedure Append
     (Records      : in out Record_Array;
      Record_Count : in out Length;
      Rec          : Record_Row;
      State        : in out Status)
   with
     Pre  => Records'First = 0 and then Record_Count <= Records'Length and then State = Ok,
     Post => Record_Count <= Records'Length
       and then (for all X in Records'Range => (if X /= Record_Count'Old then Records (X) = Records'Old (X)))
       and then (if State = Ok then
                   Record_Count = Record_Count'Old + 1 and then Records (Record_Count'Old) = Rec
                   and then Record_Count'Old < Max_Rows
                 else Record_Count = Record_Count'Old)
   is
   begin
      if Record_Count >= Records'Length or else Record_Count >= Max_Rows then
         State := No_Room;
         return;
      end if;
      Records (Record_Count) := Rec;
      Record_Count := Record_Count + 1;
   end Append;

   procedure Read_Record
     (Content    : Byte_Array;
      P          : Big;
      End_Row    : U32;
      Items      : in out Item_Array;
      Item_Count : in out Length;
      Pool       : in out Byte_Array;
      Pool_Len   : in out Length;
      Rec        : out Record_Row;
      Len        : out Big;
      Is_Close   : out Boolean;
      Result     : out Outcome;
      State      : in out Status)
   with
     Pre  => Content'First = 0 and then Items'First = 0 and then Pool'First = 0 and then P >= 0
       and then P <= Content'Length - Pair_Len and then Content'Length <= U32_Last
       and then Item_Count <= Items'Length and then Pool_Len <= Pool'Length and then State = Ok,
     Post => Item_Count <= Items'Length and then Pool_Len <= Pool'Length
       and then Item_Count >= Item_Count'Old and then Pool_Len >= Pool_Len'Old
       and then (for all X in 0 .. Item_Count'Old - 1 => Items (X) = Items'Old (X))
       and then (for all X in 0 .. Pool_Len'Old - 1 => Pool (X) = Pool'Old (X))
       and then (if Is_Close then
                   not Result.Stopped and then State = Ok and then Items = Items'Old and then Pool = Pool'Old
                   and then Item_Count = Item_Count'Old and then Pool_Len = Pool_Len'Old)
       and then (if not Is_Close and then not Result.Stopped and then State = Ok then
                   Is_Shape (Rec.Shape)
                   and then (if Shape_Of (Rec.Shape) = List then Spec.List_Fits (Rec, Items))
                   and then Spec.Encodes (Rec, Items, Pool, Content, P)
                   and then Len = Spec.Size (Rec, Items) and then Fits (Content'Length, P, Len)
                   and then (if Rec.Shape = Code (List) then Big (Rec.Value) + Big (Rec.Extent) <= Item_Count)
                   and then (if Rec.Shape = Code (Counted) then Big (Rec.Value) + Big (Rec.Extent) <= Pool_Len))
   is
      Lead    : U8;
      Id_Low  : U8;
      Id      : U16;
      Listed  : Boolean;
      Low     : U8;
      High    : Nibble;
   begin
      Is_Close := False;
      Result := Going;
      Lead := Content (P);
      Id_Low := Content (P + 1);
      Id := Id_Of (Lead, Id_Low);
      Rec := (Scope_End => End_Row, Id => Id, Shape => Code (Token), Form => 0, Value => U32 (Lead), Extent => 0);
      Len := Pair_Len;
      if Lead <= Plain_Last then
         Listed := P + List_Items_At <= Content'Length and then Is_List_Tag (Content (P + List_Tag_At));
         if Lead = Marker then
            Result := Stop (if Id_Low = Number_Tag then Heap_Marker else Heap_Unknown_Lead);
            return;
         elsif Lead = Number_Fixed then
            Frame_Number (Content, P, Id, End_Row, Clear_Nibble, Rec, Len, Result);
         elsif Lead >= Close_First and then Lead <= Close_Last then
            if Lead > Close_Fixed_Last and then Listed then
               Result := Stop (Heap_Close_List);
               return;
            end if;
            Is_Close := True;
            return;
         elsif Lead > Number_Fixed and then Lead <= Number_Fixed + Max_Number_Page then
            if Listed then
               Result := Stop (Heap_List_Lead);
               return;
            end if;
            Frame_Number (Content, P, Id, End_Row, Clear_Nibble, Rec, Len, Result);
         elsif Lead >= Open_First and then Lead <= Open_Last then
            if Listed then
               Frame_List (Content, P, Id, End_Row, Items, Item_Count, Rec, Len, Result, State);
            end if;
         elsif Lead >= Reference_First and then Lead <= Reference_Last then
            if Listed and then Content (P + List_Count_At) = Reference_Items
              and then Content (P + List_Tag_At) = Oid_Tag
            then
               Frame_Reference (Content, P, Id, End_Row, Rec, Len, Result);
            elsif Lead = Reference_Strict then
               Result :=
                 Stop
                   (if P + List_Items_At <= Content'Length and then Content (P + List_Count_At) = Reference_Items
                      and then Content (P + List_Tag_At) = Number_Tag
                    then Heap_List_Lead
                    else Heap_Reference_Form);
               return;
            elsif Listed then
               Result := Stop (Heap_List_Lead);
               return;
            end if;
         elsif Listed then
            Result := Stop (Heap_List_Lead);
            return;
         end if;
      else
         Low := Lead mod Nibble_Modulus;
         if Low < Attribute_Low_First or else Low > Attribute_Low_Last then
            Result := Stop (Heap_Unknown_Lead);
            return;
         end if;
         High := Nibble (Lead / Nibble_Modulus);
         if U8 (High) = Counted_High then
            Frame_Counted (Content, P, Id, End_Row, Pool, Pool_Len, Rec, Len, Result, State);
         elsif Known_Width (High) then
            Frame_Number (Content, P, Id, End_Row, High, Rec, Len, Result);
         else
            Result := Stop (Heap_Unknown_Lead);
            return;
         end if;
      end if;
      if Result.Stopped or else State /= Ok then
         return;
      end if;
      pragma Assert (Is_Shape (Rec.Shape));
      pragma Assert (if Shape_Of (Rec.Shape) = Token then Spec.Token_Encodes (Rec, Content, P) and then Len = Pair_Len);
      pragma Assert (Spec.Encodes (Rec, Items, Pool, Content, P));
      pragma Assert (Len = Spec.Size (Rec, Items));
   end Read_Record;

   procedure Unclose
     (Records     : in out Record_Array;
      First       : Big;
      Last        : Big;
      Scopes      : U32_Array;
      Scope_Count : in out Length;
      Content     : Byte_Array;
      Items       : Item_Array;
      Item_Count  : Big;
      Pool        : Byte_Array;
      Pool_Len    : Big;
      P           : Big)
   with
     Pre  => Records'First = 0 and then Scopes'First = 0 and then Content'First = 0 and then Items'First = 0
       and then Pool'First = 0 and then Scope_Count >= 1
       and then Framed (Records, First, Last, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P),
     Post => Scope_Count = Scope_Count'Old - 1
       and then Framed (Records, First, Last, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P)
   is
      T      : Big;
      Former : constant Record_Array := Records with Ghost;
   begin
      Framed_Bounds (Records, First, Last, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P);
      T := Big (Scopes (Scope_Count - 1));
      With_Unclosed (Records (T).Form);
      Records (T).Scope_End := U32 (Last);
      Records (T).Form := With_Bit (Records (T).Form, Unclosed, True);
      Scope_Count := Scope_Count - 1;
      After_Unclose (Former, Records, First, Last, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P);
   end Unclose;

   procedure Close_Step
     (Content      : Byte_Array;
      First        : Big;
      Records      : in out Record_Array;
      Record_Count : Length;
      Items        : Item_Array;
      Item_Count   : Length;
      Pool         : Byte_Array;
      Pool_Len     : Length;
      Scopes       : U32_Array;
      Scope_Count  : in out Length;
      P            : in out Big;
      Result       : out Outcome)
   with
     Pre  => Content'First = 0 and then Records'First = 0 and then Items'First = 0 and then Pool'First = 0
       and then Scopes'First = 0 and then P <= Content'Length - Pair_Len
       and then Framed (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P),
     Post => Scope_Count <= Scopes'Length
       and then Framed (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P)
       and then (if not Result.Stopped then P > P'Old)
   is
      R0 : constant Record_Array := Records with Ghost;
      D0 : constant Big := Scope_Count with Ghost;
   begin
      Framed_Bounds (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P);
      Close (Content, P, Records, Record_Count, Scopes, Scope_Count, Result);
      if Result.Stopped then
         After_Stop
           (R0, Records, First, Record_Count, Items, Items, Item_Count, Item_Count, Pool, Pool, Pool_Len, Pool_Len, Scopes,
            Scopes, D0, Content, P);
         return;
      end if;
      After_Close
        (R0, Records, First, Record_Count, Items, Items, Item_Count, Pool, Pool, Pool_Len, Scopes, Scopes, D0 - 1, Content,
         P);
      P := P + Pair_Len;
   end Close_Step;

   procedure Append_Step
     (Content      : Byte_Array;
      First        : Big;
      Records      : in out Record_Array;
      Record_Count : in out Length;
      Items        : Item_Array;
      Item_Count   : Length;
      Pool         : Byte_Array;
      Pool_Len     : Length;
      Scopes       : in out U32_Array;
      Scope_Count  : in out Length;
      P            : in out Big;
      Rec          : Record_Row;
      Len          : Big;
      State        : in out Status)
   with
     Pre  => Content'First = 0 and then Records'First = 0 and then Items'First = 0 and then Pool'First = 0
       and then Scopes'First = 0 and then State = Ok and then Record_Count < Max_Rows
       and then Framed (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P)
       and then Is_Shape (Rec.Shape) and then (if Shape_Of (Rec.Shape) = List then Spec.List_Fits (Rec, Items))
       and then Spec.Encodes (Rec, Items, Pool, Content, P)
       and then Len = Spec.Size (Rec, Items) and then Fits (Content'Length, P, Len)
       and then (if Rec.Shape = Code (List) then Big (Rec.Value) + Big (Rec.Extent) <= Item_Count)
       and then (if Rec.Shape = Code (Counted) then Big (Rec.Value) + Big (Rec.Extent) <= Pool_Len),
     Post => Record_Count <= Records'Length and then Scope_Count <= Scopes'Length
       and then (if State = Ok then
                   Framed (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content,
                           P)
                   and then P > P'Old)
   is
      R0  : constant Record_Array := Records with Ghost;
      S0  : constant U32_Array := Scopes with Ghost;
      C0  : constant Big := Record_Count with Ghost;
      D0  : constant Big := Scope_Count with Ghost;
      Row : Record_Row := Rec;
   begin
      Framed_Bounds (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P);
      Row.Scope_End := (if Opens (Rec.Shape) then Open_End else U32 (Record_Count + 1));
      Row.Form := Rec.Form and not Bit (Unclosed);
      Without_Unclosed (Rec.Form);
      Record_Similar (Rec, Row, Items, Pool, Content, P);
      Append (Records, Record_Count, Row, State);
      if State /= Ok then
         return;
      end if;
      if Opens (Row.Shape) then
         if Scope_Count >= Scopes'Length then
            State := No_Room;
            return;
         end if;
         Scopes (Scope_Count) := U32 (Record_Count - 1);
         Scope_Count := Scope_Count + 1;
      end if;
      After_Append
        (R0, Records, First, C0, Items, Items, Item_Count, Item_Count, Pool, Pool, Pool_Len, Pool_Len, S0, Scopes, D0,
         Scope_Count, Content, P, Len);
      P := P + Len;
   end Append_Step;

   procedure Advance_Frame
     (Content      : Byte_Array;
      First        : Big;
      Records      : in out Record_Array;
      Record_Count : in out Length;
      Items        : in out Item_Array;
      Item_Count   : in out Length;
      Pool         : in out Byte_Array;
      Pool_Len     : in out Length;
      Scopes       : in out U32_Array;
      Scope_Count  : in out Length;
      P            : in out Big;
      Result       : out Outcome;
      State        : in out Status)
   with
     Pre  => Content'First = 0 and then Records'First = 0 and then Items'First = 0 and then Pool'First = 0
       and then Scopes'First = 0 and then State = Ok and then P < Content'Length
       and then Framed (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P),
     Post => Pool_Len >= Pool_Len'Old and then Pool_Len <= Pool'Length
       and then Record_Count <= Records'Length and then Item_Count <= Items'Length
       and then Scope_Count <= Scopes'Length
       and then (for all X in 0 .. Pool_Len'Old - 1 => Pool (X) = Pool'Old (X))
       and then (if State = Ok then
                   Framed (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content,
                           P)
                   and then (if not Result.Stopped then P > P'Old))
   is
      I0       : constant Item_Array := Items with Ghost;
      P0       : constant Byte_Array := Pool with Ghost;
      IC0      : constant Big := Item_Count with Ghost;
      PL0      : constant Big := Pool_Len with Ghost;
      Rec      : Record_Row;
      Len      : Big;
      Is_Close : Boolean;
   begin
      Framed_Bounds (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P);
      Result := Going;
      if P > Content'Length - Pair_Len then
         Result := Stop (Heap_Truncated);
         return;
      end if;
      if Record_Count >= Max_Rows then
         State := No_Room;
         return;
      end if;
      Read_Record
        (Content, P, U32 (Record_Count) + 1, Items, Item_Count, Pool, Pool_Len, Rec, Len, Is_Close, Result, State);
      if State /= Ok then
         return;
      end if;
      After_Stop
        (Records, Records, First, Record_Count, I0, Items, IC0, Item_Count, P0, Pool, PL0, Pool_Len, Scopes, Scopes,
         Scope_Count, Content, P);
      if Is_Close then
         Close_Step (Content, First, Records, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, P, Result);
         return;
      end if;
      if Result.Stopped then
         return;
      end if;
      Append_Step
        (Content, First, Records, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, P, Rec, Len, State);
   end Advance_Frame;

   procedure Frame
     (Content         : Byte_Array;
      Section         : U32;
      Heap_Index      : U32;
      Records         : in out Record_Array;
      Record_Count    : in out Length;
      Items           : in out Item_Array;
      Item_Count      : in out Length;
      Pool            : in out Byte_Array;
      Pool_Len        : in out Length;
      Deviations      : in out Deviation_Array;
      Deviation_Count : in out Length;
      Scopes          : in out U32_Array;
      Heap            : out Heap_Row;
      Fault           : out Fault_Row;
      Faulted         : out Boolean;
      State           : in out Status)
   is
      First       : constant Length := Record_Count;
      Dev_Start   : constant Length := Deviation_Count;
      P           : Big := Length_Word;
      Scope_Count : Length := 0;
      Result      : Outcome := Going;
      Tail        : Span := Empty;
      Has_Len     : Boolean := False with Ghost;
      Dev         : Span := Empty with Ghost;
      I0          : Item_Array (Items'Range) with Ghost;
      P0          : Byte_Array (Pool'Range) with Ghost;
      PL0         : Big with Ghost;
      Pool_In     : constant Byte_Array := Pool with Ghost;
      PL_In       : constant Big := Pool_Len with Ghost;
   begin
      Heap := (Section => Section, Records_First => U32 (First), Records_Count => 0, Tail => Empty);
      Fault := (Section => Section, Offset => 0, Reason => 0);
      Faulted := False;
      if State /= Ok then
         return;
      end if;
      if Record_Count > Max_Rows then
         State := No_Room;
         return;
      end if;
      if Big (Be32 (Content, 0)) /= Content'Length - Length_Word then
         Deviate (Deviations, Deviation_Count, Pool, Pool_Len, Heap_Length, Heap_Index, Content, 0, Length_Word,
                  State);
         if State /= Ok then
            return;
         end if;
         Has_Len := True;
         Dev := Deviations (Dev_Start).Content;
      end if;
      pragma Assert (Length_Encodes (Has_Len, Dev, Pool, Content, 0, Content'Length));
      Framed_Start (Records, First, Items, Item_Count, Pool, Pool_Len, Scopes, Content);
      while P < Content'Length loop
         pragma Loop_Invariant (State = Ok);
         pragma Loop_Invariant
           (Framed (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P));
         pragma Loop_Invariant (Deviation_Count = Dev_Start + (if Has_Len then 1 else 0)
                                and then (for all X in 0 .. Deviation_Count - 1 =>
                                            Deviations (X) = Deviations'Loop_Entry (X)));
         pragma Loop_Invariant (Length_Encodes (Has_Len, Dev, Pool, Content, 0, Content'Length)
                                and then (if Has_Len then Big (Dev.First) + Length_Word <= Pool_Len));
         pragma Loop_Invariant (Pool_Len >= PL_In and then (for all X in 0 .. PL_In - 1 => Pool (X) = Pool_In (X)));
         pragma Loop_Variant (Increases => P);
         P0 := Pool;
         PL0 := Pool_Len;
         Advance_Frame
           (Content, First, Records, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, P, Result,
            State);
         exit when State /= Ok;
         Length_Pool (Has_Len, Dev, P0, Pool, PL0, Content);
         exit when Result.Stopped;
      end loop;
      if State /= Ok then
         return;
      end if;
      while Scope_Count > 0 loop
         pragma Loop_Invariant
           (Framed (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P));
         pragma Loop_Variant (Decreases => Scope_Count);
         Unclose (Records, First, Record_Count, Scopes, Scope_Count, Content, Items, Item_Count, Pool, Pool_Len, P);
      end loop;
      Framed_Bounds (Records, First, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Content, P);
      pragma Assert (Length_Encodes (Has_Len, Dev, Pool, Content, 0, Content'Length));
      I0 := Items;
      P0 := Pool;
      PL0 := Pool_Len;
      if P < Content'Length then
         Add_Bytes (Pool, Pool_Len, Content, P, Content'Length - P, Tail, State);
         if State /= Ok then
            return;
         end if;
         pragma Assert (Same (Content, P, Pool, Big (Tail.First), Big (Tail.Len)));
         Length_Pool (Has_Len, Dev, P0, Pool, PL0, Content);
      end if;
      pragma Assert (P + Big (Tail.Len) = Content'Length);
      pragma Assert (Fits (Pool'Length, Big (Tail.First), Big (Tail.Len)));
      pragma Assert (Same (Content, P, Pool, Big (Tail.First), Big (Tail.Len)));
      pragma Assert (Has_Len = (Deviation_Count > Dev_Start));
      pragma Assert (Dev = (if Deviation_Count > Dev_Start then Deviations (Dev_Start).Content else Empty));
      pragma Assert (Length_Encodes (Has_Len, Dev, Pool, Content, 0, Content'Length));
      Framed_Finish
        (Records, First, Record_Count, I0, Items, Item_Count, P0, Pool, PL0, Scopes, Content, P,
         Deviation_Count > Dev_Start, (if Deviation_Count > Dev_Start then Deviations (Dev_Start).Content else Empty),
         Tail);
      if Result.Stopped then
         Faulted := True;
         Fault.Offset := U32 (P);
         Fault.Reason := Code (Result.Reason);
      end if;
      Heap.Records_Count := U32 (Record_Count - First);
      Heap.Tail := Tail;
      pragma Assert (Heap.Section = Section and then Big (Heap.Records_First) = First);
      pragma Assert (Big (Heap.Records_First) + Big (Heap.Records_Count) = Record_Count);
      pragma Assert (Deviation_Count in Dev_Start .. Dev_Start + 1);
      pragma Assert (if Deviation_Count > Dev_Start then
                       Deviations (Dev_Start).Rule = Code (Heap_Length) and then Deviations (Dev_Start).Row = Heap_Index);
      pragma Assert
        (Heap_Encodes
           (Records, First, Record_Count, Items, Pool, Deviation_Count > Dev_Start,
            (if Deviation_Count > Dev_Start then Deviations (Dev_Start).Content else Empty), Heap.Tail, Content, 0,
            Content'Length));
   end Frame;

end Lw.Heap_Frame;
