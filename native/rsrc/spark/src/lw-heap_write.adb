with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Cursor;      use Lw.Cursor;
with Lw.Heap_Spec;

package body Lw.Heap_Write is

   package Spec renames Lw.Heap_Spec;

   Saturated : constant := 2 ** 33;

   function Item_Len (Kind : U32) return Big is (if Kind = Code (Wide_Oid_Item) then 1 + Wide_Oid_Len else Long_Item_Len);

   procedure Record_Len (Rec : Record_Row; Items : Item_Table; Len : out Big; Ok : out Boolean) with
     Post => (if Ok then Len in 0 .. Saturated)
   is
      Form : constant U8 := Rec.Form;
      Sum  : Big;
   begin
      Len := 0;
      Ok := True;
      if not Is_Shape (Rec.Shape) then
         Ok := False;
         return;
      end if;
      case Shape_Of (Rec.Shape) is
         when Object =>
            Len := Object_Oid_At + Oid_Len (Is_Wide (Rec.Value, Form));
         when List =>
            if Rec.Extent > Max_List_Items then
               Ok := False;
               return;
            end if;
            if Has (Form, Short_List) then
               Len := List_Items_At + Short_Item_Len * Big (Rec.Extent);
            else
               if Big (Rec.Value) + Big (Rec.Extent) > Items'Length then
                  Ok := False;
                  return;
               end if;
               Sum := List_Tag_At;
               for I in Big (Rec.Value) .. Big (Rec.Value) + Big (Rec.Extent) - 1 loop
                  pragma Loop_Invariant (Sum in List_Tag_At .. List_Tag_At + (I - Big (Rec.Value)) * (1 + Wide_Oid_Len));
                  Sum := Sum + Item_Len (Items (I).Kind);
               end loop;
               Len := Sum;
            end if;
         when Number =>
            Len := Pair_Len + Big (Rec.Extent);
         when Counted =>
            Len :=
              (if Escapes (Page_Of (Rec.Id)) and then (Rec.Extent >= Escaped_Len or else Has (Form, Long_Length))
               then Escaped_Head
               else Counted_Head)
              + Big (Rec.Extent);
         when Reference =>
            Len := Reference_Oid_At + Oid_Len (Is_Wide (Rec.Value, Form));
         when Token =>
            Len := Pair_Len;
      end case;
   end Record_Len;

   procedure Body_Len
     (Records : Record_Table;
      First   : Big;
      Count   : Big;
      Items   : Item_Table;
      Tail    : Big;
      Len     : out Big;
      Ok      : out Boolean)
   is
      One : Big;
      Rec : Record_Row;
   begin
      Len := Length_Word + Tail;
      Ok := True;
      if First > Records'Length - Count then
         Ok := False;
         return;
      end if;
      for I in First .. First + Count - 1 loop
         pragma Loop_Invariant (Ok and then Len in 0 .. Saturated);
         Rec := Records (I);
         Record_Len (Rec, Items, One, Ok);
         if not Ok then
            return;
         end if;
         Len := Len + One;
         if Opens (Rec.Shape) and then not Has (Rec.Form, Unclosed) then
            Len := Len + Pair_Len;
         end if;
         if Len > Saturated then
            Len := Saturated;
         end if;
      end loop;
   end Body_Len;

   procedure Put_Oid
     (Target : in out Bytes; Pos : in out Big; Limit : Big; Value : U32; Wide : Boolean; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Oid_Len (Wide))
       and then (if Ok then Spec.Oid_Encodes (Value, Wide, Target, Pos'Old))
   is
   begin
      if Wide then
         Put (Target, Pos, Limit, Wide_Escape_First, Ok);
         Put (Target, Pos, Limit, Wide_Escape_Second, Ok);
         Put32 (Target, Pos, Limit, Value, Ok);
      else
         Put16 (Target, Pos, Limit, U16 (Value mod U16_Modulus), Ok);
      end if;
   end Put_Oid;

   procedure Put_Head (Target : in out Bytes; Pos : in out Big; Limit : Big; Lead : U8; Low : U8; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Pair_Len)
       and then (if Ok then Spec.Head_Encodes (Lead, Low, Target, Pos'Old))
   is
   begin
      Put (Target, Pos, Limit, Lead, Ok);
      Put (Target, Pos, Limit, Low, Ok);
   end Put_Head;

   procedure Put_Value (Target : in out Bytes; Pos : in out Big; Limit : Big; Value : U32; Width : U32; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0 and then Width <= Max_Number_Width,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Big (Width))
       and then (if Ok then Spec.Value_Encodes (Value, Width, Target, Pos'Old))
   is
   begin
      case Width is
         when 1 =>
            Put (Target, Pos, Limit, Byte_Of (Value, 0), Ok);
         when 2 =>
            Put16 (Target, Pos, Limit, U16 (Value mod U16_Modulus), Ok);
         when 3 =>
            Put (Target, Pos, Limit, Byte_Of (Value, 2 * Byte_Bits), Ok);
            Put16 (Target, Pos, Limit, U16 (Value mod U16_Modulus), Ok);
         when 4 =>
            Put32 (Target, Pos, Limit, Value, Ok);
         when others =>
            if Pos > Limit then
               Ok := False;
            end if;
      end case;
   end Put_Value;

   procedure Put_Item (Target : in out Bytes; Pos : in out Big; Limit : Big; Item : Item_Row; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Item_Size (Item))
       and then (if Ok then Spec.Item_Encodes (Item, Target, Pos'Old))
   is
   begin
      if Item.Kind = Code (Number_Item) or else Item.Kind = Code (Number_Fa_Item) then
         Put (Target, Pos, Limit, (if Item.Kind = Code (Number_Item) then Number_Tag else Number_Fa_Tag), Ok);
         Put16 (Target, Pos, Limit, U16 (Item.Value mod U16_Modulus), Ok);
      elsif Item.Kind = Code (Oid_Item) or else Item.Kind = Code (Wide_Oid_Item) then
         Put (Target, Pos, Limit, Oid_Tag, Ok);
         Put_Oid (Target, Pos, Limit, Item.Value, Item.Kind = Code (Wide_Oid_Item), Ok);
      else
         Ok := False;
      end if;
   end Put_Item;

   procedure Lemma_Items_Bytes
     (Items : Item_Table; First : Big; Count : Big; Before : Bytes; After : Bytes; Start : Big)
   with
     Ghost,
     Always_Terminates,
     Pre  => First >= 0 and then Count in 0 .. Spec.Max_Items and then First + Count <= Items'Length
       and then Start in 0 .. 2 * U32_Last and then Before'Length = After'Length
       and then (for all I in After'Range =>
                   (if I >= Start and then I < Start + Spec.Items_Size (Items, First, Count) then After (I) = Before (I))),
     Post => Spec.Items_Encode (Items, First, Count, After, Start) = Spec.Items_Encode (Items, First, Count, Before, Start),
     Subprogram_Variant => (Decreases => Count)
   is
   begin
      if Count > 0 then
         Lemma_Items_Bytes (Items, First, Count - 1, Before, After, Start);
      end if;
   end Lemma_Items_Bytes;

   procedure Put_Item_Keeping
     (Target : in out Bytes;
      Pos    : in out Big;
      Limit  : Big;
      Items  : Item_Table;
      First  : Big;
      Count  : Big;
      Start  : Big;
      Ok     : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then First >= 0 and then Count in 0 .. Spec.Max_Items - 1
       and then First + Count < Items'Length and then Start in 0 .. U32_Last
       and then Pos = Start + Spec.Items_Size (Items, First, Count),
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Item_Size (Items (First + Count)))
       and then (if Ok then Spec.Item_Encodes (Items (First + Count), Target, Pos'Old))
       and then (if Ok then Spec.Items_Encode (Items, First, Count, Target, Start)
                   = Spec.Items_Encode (Items, First, Count, Target'Old, Start))
   is
      Before : constant Bytes := Target with Ghost;
   begin
      Put_Item (Target, Pos, Limit, Items (First + Count), Ok);
      if Ok then
         Lemma_Items_Bytes (Items, First, Count, Before, Target, Start);
      end if;
   end Put_Item_Keeping;

   procedure Write_List
     (Rec : Record_Row; Items : Item_Table; Target : in out Bytes; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0
       and then (if Ok then
                   Spec.List_Fits (Rec, Items)
                   and then Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.List_Size (Rec, Items))
                   and then Spec.List_Encodes (Rec, Items, Target, Pos'Old))
   is
      Start   : constant Big := Pos;
      Entered : constant Bytes := Target with Ghost;
      First   : Big;
      Count   : Big;
   begin
      if not Ok or else not Spec.List_Fits (Rec, Items) or else Start > U32_Last - List_Items_At then
         Ok := False;
         return;
      end if;
      First := Big (Rec.Value);
      Count := Big (Rec.Extent);
      Put_Head (Target, Pos, Limit, Spec.Object_Lead (Rec), Id_Byte (Rec.Id), Ok);
      Put (Target, Pos, Limit, U8 (Rec.Extent mod U8_Modulus), Ok);
      if not Ok then
         return;
      end if;
      if Has (Rec.Form, Short_List) then
         Put (Target, Pos, Limit, Short_Tag, Ok);
         if not Ok then
            return;
         end if;
         for I in 0 .. Count - 1 loop
            Put16 (Target, Pos, Limit, U16 (Items (First + I).Value mod U16_Modulus), Ok);
            pragma Assert (Pos >= 0);
            exit when not Ok;
            pragma Loop_Invariant (Ok and then Pos = Start + List_Items_At + Short_Item_Len * (I + 1) and then Pos <= Target'Length);
            pragma Loop_Invariant (Kept (Entered, Target, Start, Pos));
            pragma Loop_Invariant (Spec.Head_Encodes (Spec.Object_Lead (Rec), Id_Byte (Rec.Id), Target, Start));
            pragma Loop_Invariant (Target (Start + List_Count_At) = U8 (Rec.Extent mod U8_Modulus));
            pragma Loop_Invariant (Target (Start + List_Tag_At) = Short_Tag);
            pragma Loop_Invariant
              (for all J in 0 .. I =>
                 Be16 (Target, Start + List_Items_At + Short_Item_Len * J)
                 = U16 (Items (First + J).Value mod U16_Modulus));
         end loop;
      else
         for I in 0 .. Count - 1 loop
            Put_Item_Keeping (Target, Pos, Limit, Items, First, I, Start + List_Tag_At, Ok);
            pragma Assert (Pos >= 0);
            exit when not Ok;
            pragma Loop_Invariant
              (Ok and then Pos = Start + List_Tag_At + Spec.Items_Size (Items, First, I + 1) and then Pos <= Target'Length);
            pragma Loop_Invariant (Kept (Entered, Target, Start, Pos));
            pragma Loop_Invariant (Spec.Head_Encodes (Spec.Object_Lead (Rec), Id_Byte (Rec.Id), Target, Start));
            pragma Loop_Invariant (Target (Start + List_Count_At) = U8 (Rec.Extent mod U8_Modulus));
            pragma Loop_Invariant (Spec.Items_Encode (Items, First, I + 1, Target, Start + List_Tag_At));
         end loop;
      end if;
      pragma Assert (Pos >= 0);
   end Write_List;

   procedure Write_Object (Rec : Record_Row; Target : in out Bytes; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Oid_Record_Size (Rec, Object_Oid_At))
       and then (if Ok then Spec.Object_Encodes (Rec, Target, Pos'Old))
   is
   begin
      Put_Head (Target, Pos, Limit, Spec.Object_Lead (Rec), Id_Byte (Rec.Id), Ok);
      Put (Target, Pos, Limit, Object_Items, Ok);
      Put (Target, Pos, Limit, Number_Tag, Ok);
      Put16 (Target, Pos, Limit, U16 (Rec.Extent mod U16_Modulus), Ok);
      Put (Target, Pos, Limit, Oid_Tag, Ok);
      Put_Oid (Target, Pos, Limit, Rec.Value, Is_Wide (Rec.Value, Rec.Form), Ok);
   end Write_Object;

   procedure Write_Reference (Rec : Record_Row; Target : in out Bytes; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Oid_Record_Size (Rec, Reference_Oid_At))
       and then (if Ok then Spec.Reference_Encodes (Rec, Target, Pos'Old))
   is
   begin
      Put_Head (Target, Pos, Limit, Reference_First or Page_Of (Rec.Id), Id_Byte (Rec.Id), Ok);
      Put (Target, Pos, Limit, Reference_Items, Ok);
      Put (Target, Pos, Limit, Oid_Tag, Ok);
      Put_Oid (Target, Pos, Limit, Rec.Value, Is_Wide (Rec.Value, Rec.Form), Ok);
   end Write_Reference;

   procedure Write_Number (Rec : Record_Row; Target : in out Bytes; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0
       and then (if Ok then
                   Rec.Extent <= Max_Number_Width
                   and then Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Pair_Len + Big (Rec.Extent))
                   and then Spec.Number_Encodes (Rec, Target, Pos'Old))
   is
   begin
      if Rec.Extent > Max_Number_Width then
         Ok := False;
         return;
      end if;
      Put_Head (Target, Pos, Limit, Spec.Number_Lead (Rec), Id_Byte (Rec.Id), Ok);
      Put_Value (Target, Pos, Limit, Rec.Value, Rec.Extent, Ok);
   end Write_Number;

   procedure Write_Counted
     (Rec : Record_Row; Pool : Bytes; Target : in out Bytes; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Counted_Head_Len (Rec) + Big (Rec.Extent))
       and then (if Ok then Spec.Counted_Encodes (Rec, Pool, Target, Pos'Old))
   is
   begin
      Put_Head (Target, Pos, Limit, Counted_Opcode + Page_Of (Rec.Id), Id_Byte (Rec.Id), Ok);
      if Spec.Escaped (Rec) then
         Put (Target, Pos, Limit, Escaped_Len, Ok);
         Put16 (Target, Pos, Limit, U16 (Rec.Extent mod U16_Modulus), Ok);
      else
         Put (Target, Pos, Limit, U8 (Rec.Extent mod U8_Modulus), Ok);
      end if;
      Put_Bytes (Target, Pos, Limit, Pool, Big (Rec.Value), Big (Rec.Extent), Ok);
   end Write_Counted;

   procedure Write_Record
     (Rec    : Record_Row;
      Items  : Item_Table;
      Pool   : Bytes;
      Target : in out Bytes;
      Pos    : in out Big;
      Limit  : Big;
      Ok     : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0
       and then (if Ok then
                   Is_Shape (Rec.Shape)
                   and then (if Shape_Of (Rec.Shape) = List then Spec.List_Fits (Rec, Items))
                   and then Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Size (Rec, Items))
                   and then Spec.Encodes (Rec, Items, Pool, Target, Pos'Old))
   is
   begin
      if not Is_Shape (Rec.Shape) then
         Ok := False;
         return;
      end if;
      case Shape_Of (Rec.Shape) is
         when Object => Write_Object (Rec, Target, Pos, Limit, Ok);
         when List => Write_List (Rec, Items, Target, Pos, Limit, Ok);
         when Number => Write_Number (Rec, Target, Pos, Limit, Ok);
         when Counted => Write_Counted (Rec, Pool, Target, Pos, Limit, Ok);
         when Reference => Write_Reference (Rec, Target, Pos, Limit, Ok);
         when Token => Put_Head (Target, Pos, Limit, U8 (Rec.Value mod U8_Modulus), Id_Byte (Rec.Id), Ok);
      end case;
   end Write_Record;

   procedure Close_Until
     (Records     : Record_Table;
      Row         : Big;
      Scopes      : Words;
      Scope_Count : in out Big;
      Target      : in out Bytes;
      Pos         : in out Big;
      Limit       : Big;
      Ok          : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0 and then Scope_Count in 0 .. Scopes'Length,
     Post => Pos >= 0 and then Scope_Count in 0 .. Scopes'Length
   is
      Top  : Big;
      Open : Record_Row;
   begin
      while Ok and then Scope_Count > 0 loop
         pragma Loop_Invariant (Pos >= 0 and then Scope_Count in 1 .. Scopes'Length);
         pragma Loop_Variant (Decreases => Scope_Count);
         Top := Big (Scopes (Scope_Count - 1));
         if Top >= Records'Length then
            Ok := False;
            return;
         end if;
         Open := Records (Top);
         exit when Big (Open.Scope_End) > Row;
         Scope_Count := Scope_Count - 1;
         if not Has (Open.Form, Unclosed) then
            Put_Head (Target, Pos, Limit, Close_First or Page_Of (Open.Id), Id_Byte (Open.Id), Ok);
         end if;
      end loop;
   end Close_Until;

   procedure Write_Body
     (Records    : Record_Table;
      First      : Big;
      Count      : Big;
      Items      : Item_Table;
      Pool       : Bytes;
      Tail       : Span;
      Length_Dev : Span;
      Has_Length : Boolean;
      Scopes     : in out Words;
      Target     : in out Bytes;
      At_Offset  : Big;
      Len        : Big;
      Ok         : out Boolean)
   is
      Limit       : constant Big := At_Offset + Len;
      Pos         : Big := At_Offset;
      Scope_Count : Big := 0;
      Rec         : Record_Row;
   begin
      Ok := Len >= Length_Word and then First <= Records'Length - Count;
      if not Ok then
         return;
      end if;
      if Has_Length then
         if Length_Dev.Len /= Length_Word then
            Ok := False;
            return;
         end if;
         Put_Bytes (Target, Pos, Limit, Pool, Big (Length_Dev.First), Length_Word, Ok);
      else
         Put32 (Target, Pos, Limit, U32 ((Len - Length_Word) mod 2 ** 32), Ok);
      end if;
      for I in First .. First + Count - 1 loop
         pragma Loop_Invariant (Pos >= 0 and then Scope_Count in 0 .. Scopes'Length);
         Close_Until (Records, I, Scopes, Scope_Count, Target, Pos, Limit, Ok);
         Rec := Records (I);
         Write_Record (Rec, Items, Pool, Target, Pos, Limit, Ok);
         if Opens (Rec.Shape) then
            if Scope_Count >= Scopes'Length then
               Ok := False;
            else
               Scopes (Scope_Count) := U32 (I);
               Scope_Count := Scope_Count + 1;
            end if;
         end if;
         exit when not Ok;
      end loop;
      Close_Until (Records, Big'Last, Scopes, Scope_Count, Target, Pos, Limit, Ok);
      if Scope_Count /= 0 then
         Ok := False;
      end if;
      Put_Bytes (Target, Pos, Limit, Pool, Big (Tail.First), Big (Tail.Len), Ok);
      if Pos /= Limit then
         Ok := False;
      end if;
   end Write_Body;

end Lw.Heap_Write;
