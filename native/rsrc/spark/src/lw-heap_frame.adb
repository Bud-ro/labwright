with Lw.Octets;      use Lw.Octets;
with Lw.Rules;       use Lw.Rules;
with Lw.Heap_Format; use Lw.Heap_Format;

package body Lw.Heap_Frame is

   type Outcome is record
      Stopped : Boolean;
      Reason  : Fault_Reason;
   end record;

   Going : constant Outcome := (Stopped => False, Reason => Heap_Truncated);

   function Stop (Reason : Fault_Reason) return Outcome is ((Stopped => True, Reason => Reason));

   procedure Read_Oid
     (Content : Bytes; Q : Big; Value : out U32; Wide : out Boolean; Len : out Big; Result : out Outcome)
   with
     Pre  => Q >= 0 and then Q <= Content'Length + Object_Oid_At + 1,
     Post => (if not Result.Stopped then Len in Narrow_Oid_Len | Wide_Oid_Len and then Fits (Content'Length, Q, Len))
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

   procedure Frame_Number
     (Content : Bytes; P : Big; Id : U16; Width : Big; Flag : Boolean; Rec : out Record_Row; Len : out Big;
      Result : out Outcome)
   with
     Pre  => P >= 0 and then P <= Content'Length and then Width in 0 .. Max_Number_Width,
     Post => (if not Result.Stopped then Len >= Pair_Len and then Fits (Content'Length, P, Len))
   is
      Value : U32 := 0;
   begin
      Rec := (Scope_End => 0, Id => Id, Shape => Code (Number), Form => 0, Value => 0, Extent => 0);
      Len := 0;
      Result := Going;
      if P > Content'Length - Pair_Len - Width then
         Result := Stop (Heap_Truncated);
         return;
      end if;
      for I in 0 .. Width - 1 loop
         Value := Value * U8_Modulus + U32 (Content (P + Pair_Len + I));
      end loop;
      if Flag then
         Value := Flag_Set_Value;
      end if;
      Rec.Form := With_Bit (0, Flag_Set, Flag);
      Rec.Value := Value;
      Rec.Extent := U32 (Width);
      Len := Pair_Len + Width;
   end Frame_Number;

   procedure Frame_Counted
     (Content  : Bytes;
      P        : Big;
      Id       : U16;
      Pool     : in out Bytes;
      Pool_Len : in out Length;
      Rec      : out Record_Row;
      Len      : out Big;
      Result   : out Outcome;
      State    : in out Status)
   with
     Pre  => Pool_Len <= Pool'Length and then P >= 0 and then P < Content'Length,
     Post => Pool_Len <= Pool'Length
       and then (if not Result.Stopped and then State = Ok then Len >= Pair_Len and then Fits (Content'Length, P, Len))
   is
      Lead    : constant U8 := Content (P);
      Head    : Big := Counted_Head;
      Payload : Big;
      Long    : Boolean := False;
      Held    : Span;
   begin
      Rec := (Scope_End => 0, Id => Id, Shape => Code (Counted), Form => 0, Value => 0, Extent => 0);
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
   end Frame_Counted;

   procedure Frame_Reference
     (Content : Bytes; P : Big; Id : U16; Rec : out Record_Row; Len : out Big; Result : out Outcome)
   with
     Pre  => P >= 0 and then P <= Content'Length,
     Post => (if not Result.Stopped then Len >= Pair_Len and then Fits (Content'Length, P, Len))
   is
      Value  : U32;
      Wide   : Boolean;
      Width  : Big;
   begin
      Rec := (Scope_End => 0, Id => Id, Shape => Code (Reference), Form => 0, Value => 0, Extent => 0);
      Len := 0;
      Read_Oid (Content, P + Reference_Oid_At, Value, Wide, Width, Result);
      if Result.Stopped then
         return;
      end if;
      Rec.Form := With_Bit (0, Wide_Oid, Wide and then Value < Narrow_Limit);
      Rec.Value := Value;
      Len := Reference_Oid_At + Width;
   end Frame_Reference;

   procedure Frame_List
     (Content    : Bytes;
      P          : Big;
      Id         : U16;
      Items      : in out Item_Table;
      Item_Count : in out Length;
      Rec        : out Record_Row;
      Len        : out Big;
      Result     : out Outcome;
      State      : in out Status)
   with
     Pre  => Item_Count <= Items'Length and then P >= 0 and then Fits (Content'Length, P, List_Items_At),
     Post => Item_Count <= Items'Length
       and then (if not Result.Stopped and then State = Ok then Len >= Pair_Len and then Fits (Content'Length, P, Len))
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
      Rec := (Scope_End => 0, Id => Id, Shape => Code (List), Form => 0, Value => 0, Extent => 0);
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
           (Scope_End => 0,
            Id        => Id,
            Shape     => Code (Object),
            Form      => With_Bit (0, Wide_Oid, Wide and then Value < Narrow_Limit),
            Value     => Value,
            Extent    => U32 (Be16 (Content, P + Object_Class_At)));
         Len := Object_Oid_At + Width;
         return;
      end if;
      if N > Items'Length - Item_Count then
         State := No_Room;
         return;
      end if;
      if First_Tag = Short_Tag then
         if P + List_Items_At + Short_Item_Len * N > Content'Length then
            Result := Stop (Heap_Truncated);
            return;
         end if;
         for I in 0 .. N - 1 loop
            pragma Loop_Invariant (Item_Count = First + I);
            Items (Item_Count) :=
              (Value => U32 (Be16 (Content, P + List_Items_At + I * Short_Item_Len)), Kind => Code (Number_Item));
            Item_Count := Item_Count + 1;
         end loop;
         Rec.Form := With_Bit (0, Short_List, True);
         Rec.Value := U32 (First);
         Rec.Extent := U32 (N);
         Len := List_Items_At + Short_Item_Len * N;
         return;
      end if;
      Pos := P + List_Tag_At;
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (Item_Count = First + I and then Pos > P and then Pos <= Content'Length);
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
            Items (Item_Count) := (Value => Value, Kind => Code (if Wide then Wide_Oid_Item else Oid_Item));
            Pos := Pos + 1 + Width;
         elsif Tag = Number_Tag or else Tag = Number_Fa_Tag then
            if Pos > Content'Length - Long_Item_Len then
               Item_Count := First;
               Result := Stop (Heap_Truncated);
               return;
            end if;
            Items (Item_Count) :=
              (Value => U32 (Be16 (Content, Pos + 1)),
               Kind  => Code (if Tag = Number_Tag then Number_Item else Number_Fa_Item));
            Pos := Pos + Long_Item_Len;
         else
            Item_Count := First;
            Result := Stop (Heap_Item_Tag);
            return;
         end if;
         Item_Count := Item_Count + 1;
      end loop;
      Rec.Value := U32 (First);
      Rec.Extent := U32 (N);
      Len := Pos - P;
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
   is
      Row : U32;
   begin
      if Record_Count >= Records'Length then
         State := No_Room;
         return;
      end if;
      Row := U32 (Record_Count);
      Records (Record_Count) := Rec;
      Records (Record_Count).Scope_End := Row + 1;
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
   is
      Lead    : U8;
      Id_Low  : U8;
      Id      : U16;
      Listed  : Boolean;
      Rec     : Record_Row;
      Len     : Big;
      Low     : U8;
      High    : Nibble;
   begin
      Advance := 0;
      Result := Going;
      if P > Content'Length - Pair_Len then
         Result := Stop (Heap_Truncated);
         return;
      end if;
      Lead := Content (P);
      Id_Low := Content (P + 1);
      Id := U16 (Lead and Page_Mask) * Page_Shift + U16 (Id_Low);
      Rec := (Scope_End => 0, Id => Id, Shape => Code (Token), Form => 0, Value => U32 (Lead), Extent => 0);
      Len := Pair_Len;
      if Lead <= Plain_Last then
         Listed := P + List_Items_At <= Content'Length and then Is_List_Tag (Content (P + List_Tag_At));
         if Lead = Marker then
            Result := Stop (if Id_Low = Number_Tag then Heap_Marker else Heap_Unknown_Lead);
            return;
         elsif Lead = Number_Fixed then
            Frame_Number (Content, P, Id, 0, False, Rec, Len, Result);
         elsif Lead >= Close_First and then Lead <= Close_Last then
            if Lead > Close_Fixed_Last and then Listed then
               Result := Stop (Heap_Close_List);
               return;
            end if;
            Close (Content, P, Records, Record_Count, Scopes, Scope_Count, Result);
            if not Result.Stopped then
               Advance := Pair_Len;
            end if;
            return;
         elsif Lead > Number_Fixed and then Lead <= Number_Fixed + Max_Number_Page then
            if Listed then
               Result := Stop (Heap_List_Lead);
               return;
            end if;
            Frame_Number (Content, P, Id, 0, False, Rec, Len, Result);
         elsif Lead >= Open_First and then Lead <= Open_Last then
            if Listed then
               Frame_List (Content, P, Id, Items, Item_Count, Rec, Len, Result, State);
            end if;
         elsif Lead >= Reference_First and then Lead <= Reference_Last then
            if Listed and then Content (P + List_Count_At) = Reference_Items
              and then Content (P + List_Tag_At) = Oid_Tag
            then
               Frame_Reference (Content, P, Id, Rec, Len, Result);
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
            Frame_Counted (Content, P, Id, Pool, Pool_Len, Rec, Len, Result, State);
         elsif Known_Width (High) then
            Frame_Number (Content, P, Id, Width_Of (High), High = Set_Nibble, Rec, Len, Result);
         else
            Result := Stop (Heap_Unknown_Lead);
            return;
         end if;
      end if;
      if Result.Stopped or else State /= Ok then
         return;
      end if;
      Append (Records, Record_Count, Scopes, Scope_Count, Rec, State);
      Advance := Len;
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
