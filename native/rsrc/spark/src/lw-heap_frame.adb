with Lw.Octets;      use Lw.Octets;
with Lw.Rules;       use Lw.Rules;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Heap_Spec;

package body Lw.Heap_Frame is

   package Spec renames Lw.Heap_Spec;

   type Outcome is record
      Stopped : Boolean;
      Reason  : Fault_Reason;
   end record;

   Going : constant Outcome := (Stopped => False, Reason => Heap_Truncated);

   function Stop (Reason : Fault_Reason) return Outcome is ((Stopped => True, Reason => Reason));

   function Heads (Content : Bytes; P : Big; Id : U16) return Boolean is
     (Fits (Content'Length, P, Pair_Len) and then Id = Id_Of (Content (P), Content (P + 1)))
   with Ghost;

   procedure Read_Oid
     (Content : Bytes; Q : Big; Value : out U32; Wide : out Boolean; Len : out Big; Result : out Outcome)
   with
     Pre  => Q >= 0 and then Q <= Content'Length + Object_Oid_At + 1,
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
   with Post => (if Wide or else Value < Narrow_Limit then Is_Wide (Value, Wide_Form'Result) = Wide);

   function Number_Value (Content : Bytes; At_Offset : Big; Width : Big) return U32 is
     (case Width is
        when 1 => U32 (Content (At_Offset)),
        when 2 => U32 (Be16 (Content, At_Offset)),
        when 3 => U32 (Content (At_Offset)) * U16_Modulus + U32 (Be16 (Content, At_Offset + 1)),
        when 4 => Be32 (Content, At_Offset),
        when others => 0)
   with
     Pre  => Width in 0 .. Max_Number_Width and then Fits (Content'Length, At_Offset, Width),
     Post => Spec.Value_Encodes (Number_Value'Result, U32 (Width), Content, At_Offset);

   procedure Frame_Number
     (Content : Bytes; P : Big; Id : U16; End_Row : U32; High : Nibble; Rec : out Record_Row; Len : out Big; Result : out Outcome)
   with
     Pre  => P >= 0 and then P <= U32_Last and then Known_Width (High) and then Heads (Content, P, Id)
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
     (Content  : Bytes;
      P        : Big;
      Id       : U16;
      End_Row  : U32;
      Pool     : in out Bytes;
      Pool_Len : in out Length;
      Rec      : out Record_Row;
      Len      : out Big;
      Result   : out Outcome;
      State    : in out Status)
   with
     Pre  => Pool_Len <= Pool'Length and then P >= 0 and then P < Content'Length and then Heads (Content, P, Id)
       and then (Content (P) and Page_Mask) <= Max_Number_Page
       and then Content (P) = Counted_Opcode + (Content (P) and Page_Mask),
     Post => Pool_Len <= Pool'Length and then Rec.Shape = Code (Counted)
       and then (if not Result.Stopped and then State = Ok then
                   Len = Spec.Counted_Head_Len (Rec) + Big (Rec.Extent) and then Fits (Content'Length, P, Len)
                   and then Spec.Counted_Encodes (Rec, Pool, Content, P))
   is
      Lead    : constant U8 := Content (P);
      Head    : Big := Counted_Head;
      Payload : Big;
      Long    : Boolean := False;
      Held    : Span;
   begin
      Rec := (Scope_End => End_Row, Id => Id, Shape => Code (Counted), Form => 0, Value => 0, Extent => 0);
      Len := 0;
      Result := Going;
      if P > Content'Length - Counted_Head then
         Result := Stop (Heap_Truncated);
         return;
      end if;
      Payload := Big (Content (P + Counted_Len_At));
      if Lead /= Counted_Plain and then Payload = Escaped_Len then
         if P > Content'Length - Escaped_Head then
            Result := Stop (Heap_Truncated);
            return;
         end if;
         Head := Escaped_Head;
         Payload := Big (Be16 (Content, P + Counted_Head));
         Long := Payload < Escaped_Len;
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
         pragma Assert (if Head = Escaped_Head then Rec.Extent = U32 (Be16 (Content, P + Counted_Head)));
         pragma Assert (Has (Rec.Form, Long_Length) = Long);
         pragma Assert (Page_Of (Id) = (Lead and Page_Mask));
         pragma Assert (Spec.Counted_Head_Len (Rec) = Head);
         pragma Assert (Same (Content, P + Head, Pool, Big (Rec.Value), Big (Rec.Extent)));
         pragma Assert (Spec.Payload_Encodes (Rec, Pool, Content, P));
      end if;
   end Frame_Counted;

   procedure Frame_Reference
     (Content : Bytes; P : Big; Id : U16; End_Row : U32; Rec : out Record_Row; Len : out Big; Result : out Outcome)
   with
     Pre  => P >= 0 and then P <= U32_Last and then Heads (Content, P, Id)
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
     (Old_Items : Item_Table; New_Items : Item_Table; First : Big; Count : Big; B : Bytes; At_Offset : Big)
   with
     Ghost,
     Always_Terminates,
     Pre  => First >= 0 and then Count in 0 .. Spec.Max_Items and then First + Count <= Old_Items'Length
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
     (Items : in out Item_Table; First : Big; Count : Big; Item : Item_Row; B : Bytes; Start : Big)
   with
     Pre  => First >= 0 and then Count in 0 .. Spec.Max_Items - 1 and then First + Count < Items'Length
       and then Start in 0 .. 2 * U32_Last,
     Post => Items (First + Count) = Item
       and then (for all J in Items'Range => (if J /= First + Count then Items (J) = Items'Old (J)))
       and then Spec.Items_Size (Items, First, Count) = Spec.Items_Size (Items'Old, First, Count)
       and then Spec.Items_Encode (Items, First, Count, B, Start) = Spec.Items_Encode (Items'Old, First, Count, B, Start)
   is
      Before : constant Item_Table := Items with Ghost;
   begin
      Items (First + Count) := Item;
      Lemma_Items_Frame (Before, Items, First, Count, B, Start);
   end Put_Item;

   procedure Frame_List
     (Content    : Bytes;
      P          : Big;
      Id         : U16;
      End_Row    : U32;
      Items      : in out Item_Table;
      Item_Count : in out Length;
      Rec        : out Record_Row;
      Len        : out Big;
      Result     : out Outcome;
      State      : in out Status)
   with
     Pre  => Item_Count <= Items'Length and then P >= 0 and then P <= U32_Last
       and then Fits (Content'Length, P, List_Items_At) and then Heads (Content, P, Id)
       and then Content (P) = (Open_First or (Content (P) and Page_Mask)),
     Post => Item_Count <= Items'Length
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
      N         : constant Big := Big (Content (P + List_Count_At));
      First_Tag : constant U8 := Content (P + List_Tag_At);
      First     : constant Length := Item_Count;
      Value     : U32;
      Wide      : Boolean;
      Width     : Big;
      Pos       : Big;
      Tag       : U8;
   begin
      Rec := (Scope_End => End_Row, Id => Id, Shape => Code (List), Form => 0, Value => 0, Extent => 0);
      Len := 0;
      Result := Going;
      if N = Big (Object_Items) and then First_Tag = Number_Tag and then P + Object_Oid_At <= Content'Length
        and then Content (P + Object_Oid_Tag_At) = Oid_Tag
      then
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
         return;
      end if;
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
         for I in 0 .. N - 1 loop
            Items (Item_Count) :=
              (Value => U32 (Be16 (Content, P + List_Items_At + I * Short_Item_Len)), Kind => Code (Number_Item));
            Item_Count := Item_Count + 1;
            pragma Loop_Invariant (Item_Count = First + I + 1);
            pragma Loop_Invariant
              (for all J in 0 .. I =>
                 Be16 (Content, P + List_Items_At + Short_Item_Len * J) = U16 (Items (First + J).Value mod U16_Modulus));
         end loop;
         Rec.Form := With_Bit (0, Short_List, True);
         Len := List_Items_At + Short_Item_Len * N;
         pragma Assert (Has (Rec.Form, Short_List));
         pragma Assert (Spec.List_Fits (Rec, Items));
         pragma Assert (Len = Spec.List_Size (Rec, Items));
         pragma Assert (Spec.Short_Items_Encode (Rec, Items, Content, P));
         return;
      end if;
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
         pragma Loop_Invariant (Pos = P + List_Tag_At + Spec.Items_Size (Items, First, I + 1));
         pragma Loop_Invariant (Spec.Items_Encode (Items, First, I + 1, Content, P + List_Tag_At));
      end loop;
      Len := Pos - P;
      pragma Assert (not Has (Rec.Form, Short_List));
      pragma Assert (Len = List_Tag_At + Spec.Items_Size (Items, First, N));
      pragma Assert (Spec.Items_Encode (Items, First, N, Content, P + List_Tag_At));
      pragma Assert (Big (Rec.Value) = First and then Big (Rec.Extent) = N);
      pragma Assert (Spec.Items_Encode (Items, Big (Rec.Value), Big (Rec.Extent), Content, P + List_Tag_At));
      pragma Assert (Spec.List_Fits (Rec, Items));
      pragma Assert (Len = Spec.List_Size (Rec, Items));
   end Frame_List;

   procedure Close
     (Content     : Bytes;
      P           : Big;
      Records     : in out Record_Table;
      Record_Count : Length;
      Scopes      : Words;
      Scope_Count : in out Length;
      Result      : out Outcome)
   with
     Pre  => Fits (Content'Length, P, Pair_Len) and then Record_Count <= Records'Length
       and then Scope_Count <= Scopes'Length,
     Post => Scope_Count <= Scopes'Length
       and then (for all R in Records'Range => Records (R).Id = Records'Old (R).Id
                   and then Records (R).Shape = Records'Old (R).Shape and then Records (R).Form = Records'Old (R).Form
                   and then Records (R).Value = Records'Old (R).Value
                   and then Records (R).Extent = Records'Old (R).Extent)
       and then (if not Result.Stopped then
                   Scope_Count = Scope_Count'Old - 1 and then Scope_Count < Scopes'Length
                   and then Big (Scopes (Scope_Count)) < Record_Count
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
     (Records      : in out Record_Table;
      Record_Count : in out Length;
      Scopes       : in out Words;
      Scope_Count  : in out Length;
      Rec          : Record_Row;
      State        : in out Status)
   with
     Pre  => Record_Count <= Records'Length and then Scope_Count <= Scopes'Length,
     Post => Record_Count <= Records'Length and then Scope_Count <= Scopes'Length
       and then Record_Count >= Record_Count'Old
       and then (if State = Ok then Record_Count = Record_Count'Old + 1 and then Records (Record_Count'Old) = Rec)
   is
      Row : U32;
   begin
      if Record_Count >= Records'Length then
         State := No_Room;
         return;
      end if;
      Row := U32 (Record_Count);
      Records (Record_Count) := Rec;
      Record_Count := Record_Count + 1;
      if Opens (Rec.Shape) then
         if Scope_Count >= Scopes'Length then
            State := No_Room;
            return;
         end if;
         Scopes (Scope_Count) := Row;
         Scope_Count := Scope_Count + 1;
      end if;
   end Append;

   procedure Step
     (Content      : Bytes;
      P            : Big;
      Records      : in out Record_Table;
      Record_Count : in out Length;
      Items        : in out Item_Table;
      Item_Count   : in out Length;
      Pool         : in out Bytes;
      Pool_Len     : in out Length;
      Scopes       : in out Words;
      Scope_Count  : in out Length;
      Advance      : out Big;
      Result       : out Outcome;
      State        : in out Status)
   with
     Pre  => P >= 0 and then P < Content'Length and then Record_Count <= Records'Length
       and then Item_Count <= Items'Length and then Pool_Len <= Pool'Length and then Scope_Count <= Scopes'Length,
     Post => Record_Count <= Records'Length and then Item_Count <= Items'Length and then Pool_Len <= Pool'Length
       and then Scope_Count <= Scopes'Length and then Record_Count >= Record_Count'Old
       and then (if not Result.Stopped and then State = Ok then Advance >= Pair_Len
                   and then Fits (Content'Length, P, Advance))
       and then (if not Result.Stopped and then State = Ok then
                   (Record_Count = Record_Count'Old + 1
                    and then Spec.Encodes (Records (Record_Count'Old), Items, Pool, Content, P)
                    and then Advance = Spec.Size (Records (Record_Count'Old), Items))
                   or else
                   (Record_Count = Record_Count'Old and then Advance = Pair_Len
                    and then Scope_Count < Scopes'Length and then Big (Scopes (Scope_Count)) < Record_Count
                    and then Spec.Close_Encodes (Records (Big (Scopes (Scope_Count))), Content, P)))
   is
      Lead    : U8;
      Id_Low  : U8;
      Id      : U16;
      Listed  : Boolean;
      Rec     : Record_Row;
      Len     : Big;
      Low     : U8;
      High    : Nibble;
      End_Row : U32;
   begin
      Advance := 0;
      Result := Going;
      if P > Content'Length - Pair_Len then
         Result := Stop (Heap_Truncated);
         return;
      end if;
      End_Row := U32 (Record_Count) + 1;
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
            Close (Content, P, Records, Record_Count, Scopes, Scope_Count, Result);
            if not Result.Stopped then
               Advance := Pair_Len;
               pragma Assert (Spec.Close_Encodes (Records (Big (Scopes (Scope_Count))), Content, P));
            end if;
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
      Append (Records, Record_Count, Scopes, Scope_Count, Rec, State);
      Advance := Len;
      if State = Ok then
         pragma Assert (Records (Record_Count - 1) = Rec);
         pragma Assert (Spec.Encodes (Records (Record_Count - 1), Items, Pool, Content, P));
         pragma Assert (Advance = Spec.Size (Records (Record_Count - 1), Items));
      end if;
   end Step;

   procedure Frame
     (Content         : Bytes;
      Section         : U32;
      Heap_Index      : U32;
      Records         : in out Record_Table;
      Record_Count    : in out Length;
      Items           : in out Item_Table;
      Item_Count      : in out Length;
      Pool            : in out Bytes;
      Pool_Len        : in out Length;
      Deviations      : in out Deviation_Table;
      Deviation_Count : in out Length;
      Scopes          : in out Words;
      Heap            : out Heap_Row;
      Fault           : out Fault_Row;
      Faulted         : out Boolean;
      State           : in out Status)
   is
      First       : constant Length := Record_Count;
      P           : Big := Length_Word;
      Scope_Count : Length := 0;
      Advance     : Big;
      Result      : Outcome := Going;
      Tail        : Span := Empty;
      Top         : Big;
   begin
      Heap := (Section => Section, Records_First => U32 (First), Records_Count => 0, Tail => Empty);
      Fault := (Section => Section, Offset => 0, Reason => 0);
      Faulted := False;
      if Big (Be32 (Content, 0)) /= Content'Length - Length_Word then
         Deviate (Deviations, Deviation_Count, Pool, Pool_Len, Heap_Length, Heap_Index, Content, 0, Length_Word,
                  State);
      end if;
      while State = Ok and then P < Content'Length loop
         pragma Loop_Invariant (Record_Count <= Records'Length and then Item_Count <= Items'Length
                                and then Pool_Len <= Pool'Length and then Scope_Count <= Scopes'Length
                                and then Record_Count >= First and then P in Length_Word .. Content'Length - 1);
         pragma Loop_Variant (Increases => P);
         Step (Content, P, Records, Record_Count, Items, Item_Count, Pool, Pool_Len, Scopes, Scope_Count, Advance,
               Result, State);
         exit when Result.Stopped or else State /= Ok;
         P := P + Advance;
      end loop;
      if State /= Ok then
         return;
      end if;
      for S in 0 .. Scope_Count - 1 loop
         pragma Loop_Invariant (Record_Count <= Records'Length);
         Top := Big (Scopes (S));
         if Top < Record_Count then
            Records (Top).Scope_End := U32 (Record_Count);
            Records (Top).Form := With_Bit (Records (Top).Form, Unclosed, True);
         end if;
      end loop;
      if P < Content'Length then
         Add_Bytes (Pool, Pool_Len, Content, P, Content'Length - P, Tail, State);
      end if;
      if Result.Stopped then
         Faulted := True;
         Fault.Offset := U32 (P);
         Fault.Reason := Code (Result.Reason);
      end if;
      Heap.Records_Count := U32 (Record_Count - First);
      Heap.Tail := Tail;
   end Frame;

end Lw.Heap_Frame;
