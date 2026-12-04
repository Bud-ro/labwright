with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Cursor;      use Lw.Cursor;

package body Lw.Heap_Write is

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
     Post => Pos >= 0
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

   procedure Write_Items
     (Rec : Record_Row; Items : Item_Table; Target : in out Bytes; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0
   is
      Short : constant Boolean := Has (Rec.Form, Short_List);
      Item  : Item_Row;
   begin
      if Big (Rec.Value) + Big (Rec.Extent) > Items'Length then
         Ok := False;
         return;
      end if;
      if Short then
         Put (Target, Pos, Limit, Short_Tag, Ok);
      end if;
      for I in Big (Rec.Value) .. Big (Rec.Value) + Big (Rec.Extent) - 1 loop
         pragma Loop_Invariant (Pos >= 0);
         Item := Items (I);
         if Short then
            Put16 (Target, Pos, Limit, U16 (Item.Value mod U16_Modulus), Ok);
         elsif Item.Kind = Code (Number_Item) or else Item.Kind = Code (Number_Fa_Item) then
            Put (Target, Pos, Limit, (if Item.Kind = Code (Number_Item) then Number_Tag else Number_Fa_Tag), Ok);
            Put16 (Target, Pos, Limit, U16 (Item.Value mod U16_Modulus), Ok);
         elsif Item.Kind = Code (Oid_Item) or else Item.Kind = Code (Wide_Oid_Item) then
            Put (Target, Pos, Limit, Oid_Tag, Ok);
            Put_Oid (Target, Pos, Limit, Item.Value, Item.Kind = Code (Wide_Oid_Item), Ok);
         else
            Ok := False;
         end if;
         exit when not Ok;
      end loop;
   end Write_Items;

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
   is
      Page  : constant U8 := Page_Of (Rec.Id);
      Low   : constant U8 := Id_Byte (Rec.Id);
      Form  : constant U8 := Rec.Form;
   begin
      if not Is_Shape (Rec.Shape) then
         Ok := False;
         return;
      end if;
      case Shape_Of (Rec.Shape) is
         when Object =>
            Put (Target, Pos, Limit, Open_First or Page, Ok);
            Put (Target, Pos, Limit, Low, Ok);
            Put (Target, Pos, Limit, Object_Items, Ok);
            Put (Target, Pos, Limit, Number_Tag, Ok);
            Put16 (Target, Pos, Limit, U16 (Rec.Extent mod U16_Modulus), Ok);
            Put (Target, Pos, Limit, Oid_Tag, Ok);
            Put_Oid (Target, Pos, Limit, Rec.Value, Is_Wide (Rec.Value, Form), Ok);
         when List =>
            Put (Target, Pos, Limit, Open_First or Page, Ok);
            Put (Target, Pos, Limit, Low, Ok);
            Put (Target, Pos, Limit, U8 (Rec.Extent mod U8_Modulus), Ok);
            Write_Items (Rec, Items, Target, Pos, Limit, Ok);
         when Number =>
            if Rec.Extent > Max_Number_Width then
               Ok := False;
               return;
            end if;
            Put (Target, Pos, Limit,
                 U8 (Nibble_Of_Width (Rec.Extent, Has (Form, Flag_Set))) * Nibble_Modulus + Attribute_Low_First + Page,
                 Ok);
            Put (Target, Pos, Limit, Low, Ok);
            for I in reverse 0 .. Natural (Rec.Extent) - 1 loop
               pragma Loop_Invariant (Pos >= 0);
               Put (Target, Pos, Limit, Byte_Of (Rec.Value, I * Byte_Bits), Ok);
            end loop;
         when Counted =>
            Put (Target, Pos, Limit, Counted_Opcode + Page, Ok);
            Put (Target, Pos, Limit, Low, Ok);
            if Escapes (Page) and then (Rec.Extent >= Escaped_Len or else Has (Form, Long_Length)) then
               Put (Target, Pos, Limit, Escaped_Len, Ok);
               Put16 (Target, Pos, Limit, U16 (Rec.Extent mod U16_Modulus), Ok);
            else
               Put (Target, Pos, Limit, U8 (Rec.Extent mod U8_Modulus), Ok);
            end if;
            Put_Bytes (Target, Pos, Limit, Pool, Big (Rec.Value), Big (Rec.Extent), Ok);
         when Reference =>
            Put (Target, Pos, Limit, Reference_First or Page, Ok);
            Put (Target, Pos, Limit, Low, Ok);
            Put (Target, Pos, Limit, Reference_Items, Ok);
            Put (Target, Pos, Limit, Oid_Tag, Ok);
            Put_Oid (Target, Pos, Limit, Rec.Value, Is_Wide (Rec.Value, Form), Ok);
         when Token =>
            Put (Target, Pos, Limit, U8 (Rec.Value mod U8_Modulus), Ok);
            Put (Target, Pos, Limit, Low, Ok);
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
            Put (Target, Pos, Limit, Close_First or Page_Of (Open.Id), Ok);
            Put (Target, Pos, Limit, Id_Byte (Open.Id), Ok);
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
