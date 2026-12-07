with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Stream_Lemmas; use Lw.Heap_Stream_Lemmas;

package body Lw.Heap_Write is

   package Spec renames Lw.Heap_Spec;

   function Item_Len (Kind : U32) return Big is (if Kind = Code (Wide_Oid_Item) then 1 + Wide_Oid_Len else Long_Item_Len);

   procedure Record_Len (Rec : Record_Row; Items : Item_Array; Len : out Big; Ok : out Boolean) is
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
                  pragma Loop_Invariant (Sum = List_Tag_At + Spec.Items_Size (Items, Big (Rec.Value), I - Big (Rec.Value)));
                  Sum := Sum + Item_Len (Items (I).Kind);
               end loop;
               Len := Sum;
            end if;
         when Number =>
            Len := Pair_Len + Big (Rec.Extent);
         when Counted =>
            Len := Spec.Counted_Head_Len (Rec) + Big (Rec.Extent);
         when Reference =>
            Len := Reference_Oid_At + Oid_Len (Is_Wide (Rec.Value, Form));
         when Token =>
            Len := Pair_Len;
      end case;
   end Record_Len;

   procedure Body_Len
     (Records : Record_Array;
      First   : Big;
      Count   : Big;
      Items   : Item_Array;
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
         pragma Loop_Invariant
           (if Lw.Heap_Complete.Shaped (Records, First, Count, Items) then
              Len = Big'Min (Saturated, Length_Word + Tail + Lw.Heap_Complete.Sum (Records, First, Items, I)));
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
     (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Value : U32; Wide : Boolean; Ok : in out Boolean)
   with
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Oid_Len (Wide))
       and then (if Ok then Spec.Oid_Encodes (Value, Wide, Target, Pos'Old))
       and then (if Ok'Old and then Pos'Old + Oid_Len (Wide) <= Limit then Ok)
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

   procedure Put_Head (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Lead : U8; Low : U8; Ok : in out Boolean)
   with
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Pair_Len)
       and then (if Ok then Spec.Head_Encodes (Lead, Low, Target, Pos'Old))
       and then (if Ok'Old and then Pos'Old + Pair_Len <= Limit then Ok)
   is
   begin
      Put (Target, Pos, Limit, Lead, Ok);
      Put (Target, Pos, Limit, Low, Ok);
   end Put_Head;

   procedure Put_Value (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Value : U32; Width : U32; Ok : in out Boolean)
   with
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0 and then Width <= Max_Number_Width,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Big (Width))
       and then (if Ok then Spec.Value_Encodes (Value, Width, Target, Pos'Old))
       and then (if Ok'Old and then Pos'Old + Big (Width) <= Limit then Ok)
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

   procedure Put_Item (Target : in out Byte_Array; Pos : in out Big; Limit : Big; Item : Item_Row; Ok : in out Boolean)
   with
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Item_Size (Item))
       and then (if Ok then Spec.Item_Encodes (Item, Target, Pos'Old))
       and then (if Ok'Old and then Lw.Heap_Complete.Item_Valid (Item) and then Pos'Old + Spec.Item_Size (Item) <= Limit
                 then Ok)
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
     (Items : Item_Array; First : Big; Count : Big; Before : Byte_Array; After : Byte_Array; Start : Big)
   with
     Ghost,
     Always_Terminates,
     Pre  => Items'First = 0 and then Before'First = 0 and then After'First = 0 and then First >= 0
       and then Count in 0 .. Spec.Max_Items and then First + Count <= Items'Length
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
     (Target : in out Byte_Array;
      Pos    : in out Big;
      Limit  : Big;
      Items  : Item_Array;
      First  : Big;
      Count  : Big;
      Start  : Big;
      Ok     : in out Boolean)
   with
     Pre  => Target'First = 0 and then Items'First = 0 and then Limit <= Target'Length and then First >= 0
       and then Count in 0 .. Spec.Max_Items - 1
       and then First + Count < Items'Length and then Start in 0 .. U32_Last
       and then Pos = Start + Spec.Items_Size (Items, First, Count),
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Item_Size (Items (First + Count)))
       and then (if Ok then Spec.Item_Encodes (Items (First + Count), Target, Pos'Old))
       and then (if Ok then Spec.Items_Encode (Items, First, Count, Target, Start)
                   = Spec.Items_Encode (Items, First, Count, Target'Old, Start))
       and then (if Ok'Old and then Lw.Heap_Complete.Item_Valid (Items (First + Count))
                   and then Pos'Old + Spec.Item_Size (Items (First + Count)) <= Limit
                 then Ok)
   is
      Before : constant Byte_Array := Target with Ghost;
   begin
      Put_Item (Target, Pos, Limit, Items (First + Count), Ok);
      if Ok then
         Lemma_Items_Bytes (Items, First, Count, Before, Target, Start);
      end if;
   end Put_Item_Keeping;

   procedure Shorts_Be16 (Rec : Record_Row; Items : Item_Array; B : Byte_Array; Start : Big) with
     Ghost,
     Always_Terminates,
     Pre  => Items'First = 0 and then B'First = 0 and then Spec.List_Fits (Rec, Items) and then Start in 0 .. U32_Last
       and then Fits (B'Length, Start, List_Items_At + Short_Item_Len * Big (Rec.Extent))
       and then (for all J in 0 .. Big (Rec.Extent) - 1 =>
                   B (Start + List_Items_At + Short_Item_Len * J)
                   = High_Byte (U16 (Items (Big (Rec.Value) + J).Value mod U16_Modulus))
                   and then B (Start + List_Items_At + Short_Item_Len * J + 1)
                            = Low_Byte (U16 (Items (Big (Rec.Value) + J).Value mod U16_Modulus))),
     Post => Spec.Short_Items_Encode (Rec, Items, B, Start)
   is
   begin
      null;
   end Shorts_Be16;

   procedure Put_Shorts
     (Rec : Record_Row; Items : Item_Array; Target : in out Byte_Array; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Items'First = 0 and then Target'First = 0 and then Ok and then Spec.List_Fits (Rec, Items)
       and then Limit <= Target'Length
       and then Pos in List_Items_At .. U32_Last and then Pos <= Target'Length,
     Post => Pos >= 0
       and then (if Ok then
                   Pos = Pos'Old + Short_Item_Len * Big (Rec.Extent) and then Pos <= Target'Length
                   and then Kept (Target'Old, Target, Pos'Old, Pos)
                   and then Spec.Short_Items_Encode (Rec, Items, Target, Pos'Old - List_Items_At))
       and then (if Pos'Old + Short_Item_Len * Big (Rec.Extent) <= Limit then Ok)
   is
      Base    : constant Big := Pos;
      First   : constant Big := Big (Rec.Value);
      Entered : constant Byte_Array := Target with Ghost;
      Prior   : Byte_Array (Target'Range) with Ghost;
   begin
      for I in 0 .. Big (Rec.Extent) - 1 loop
         Prior := Target;
         Put16 (Target, Pos, Limit, U16 (Items (First + I).Value mod U16_Modulus), Ok);
         exit when not Ok;
         pragma Assert
           (for all J in 0 .. I - 1 =>
              Target (Base + Short_Item_Len * J) = Prior (Base + Short_Item_Len * J)
              and then Target (Base + Short_Item_Len * J + 1) = Prior (Base + Short_Item_Len * J + 1));
         pragma Assert (Target (Base + Short_Item_Len * I) = High_Byte (U16 (Items (First + I).Value mod U16_Modulus)));
         pragma Assert (Target (Base + Short_Item_Len * I + 1) = Low_Byte (U16 (Items (First + I).Value mod U16_Modulus)));
         pragma Loop_Invariant (Ok and then Pos = Base + Short_Item_Len * (I + 1) and then Pos <= Target'Length);
         pragma Loop_Invariant (Kept (Entered, Target, Base, Pos));
         pragma Loop_Invariant
           (for all J in 0 .. I =>
              Target (Base + Short_Item_Len * J) = High_Byte (U16 (Items (First + J).Value mod U16_Modulus))
              and then Target (Base + Short_Item_Len * J + 1) = Low_Byte (U16 (Items (First + J).Value mod U16_Modulus)));
      end loop;
      if Ok then
         Shorts_Be16 (Rec, Items, Target, Base - List_Items_At);
      end if;
   end Put_Shorts;

   procedure Put_Items
     (Items : Item_Array; First : Big; Count : Big; Target : in out Byte_Array; Pos : in out Big; Limit : Big;
      Ok    : in out Boolean)
   with
     Pre  => Items'First = 0 and then Target'First = 0 and then Ok and then First in 0 .. U32_Last
       and then Count in 0 .. Spec.Max_Items
       and then First + Count <= Items'Length and then Limit <= Target'Length and then Pos in 0 .. U32_Last
       and then Pos <= Target'Length,
     Post => Pos >= 0
       and then (if Ok then
                   Pos = Pos'Old + Spec.Items_Size (Items, First, Count) and then Pos <= Target'Length
                   and then Kept (Target'Old, Target, Pos'Old, Pos)
                   and then Spec.Items_Encode (Items, First, Count, Target, Pos'Old))
       and then (if Lw.Heap_Complete.Items_Valid (Items, First, Count)
                   and then Pos'Old + Spec.Items_Size (Items, First, Count) <= Limit
                 then Ok)
   is
      Start   : constant Big := Pos;
      Entered : constant Byte_Array := Target with Ghost;
      H       : constant Boolean :=
        Lw.Heap_Complete.Items_Valid (Items, First, Count) and then Start + Spec.Items_Size (Items, First, Count) <= Limit
      with Ghost;
   begin
      for I in 0 .. Count - 1 loop
         Lw.Heap_Complete.Items_Size_Mono (Items, First, I + 1, Count);
         Put_Item_Keeping (Target, Pos, Limit, Items, First, I, Start, Ok);
         pragma Assert (if H then Ok);
         exit when not Ok;
         pragma Loop_Invariant (Ok and then Pos = Start + Spec.Items_Size (Items, First, I + 1));
         pragma Loop_Invariant (Pos <= Target'Length and then Kept (Entered, Target, Start, Pos));
         pragma Loop_Invariant (Spec.Items_Encode (Items, First, I + 1, Target, Start));
      end loop;
   end Put_Items;

   procedure Write_List
     (Rec : Record_Row; Items : Item_Array; Target : in out Byte_Array; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Items'First = 0 and then Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0
       and then (if Ok then
                   Spec.List_Fits (Rec, Items)
                   and then Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.List_Size (Rec, Items))
                   and then Spec.List_Encodes (Rec, Items, Target, Pos'Old))
       and then (if Ok'Old and then Spec.List_Fits (Rec, Items)
                   and then (Has (Rec.Form, Short_List)
                             or else Lw.Heap_Complete.Items_Valid (Items, Big (Rec.Value), Big (Rec.Extent)))
                   and then Pos'Old + Spec.List_Size (Rec, Items) <= Limit and then Pos'Old <= Margin_Last
                 then Ok)
   is
      Start : constant Big := Pos;
   begin
      if not Ok or else not Spec.List_Fits (Rec, Items) or else Start > U32_Last - List_Items_At then
         Ok := False;
         return;
      end if;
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
         Put_Shorts (Rec, Items, Target, Pos, Limit, Ok);
      else
         Put_Items (Items, Big (Rec.Value), Big (Rec.Extent), Target, Pos, Limit, Ok);
      end if;
   end Write_List;

   procedure Write_Object (Rec : Record_Row; Target : in out Byte_Array; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Oid_Record_Size (Rec, Object_Oid_At))
       and then (if Ok then Spec.Object_Encodes (Rec, Target, Pos'Old))
       and then (if Ok'Old and then Pos'Old + Spec.Oid_Record_Size (Rec, Object_Oid_At) <= Limit then Ok)
   is
   begin
      Put_Head (Target, Pos, Limit, Spec.Object_Lead (Rec), Id_Byte (Rec.Id), Ok);
      Put (Target, Pos, Limit, Object_Items, Ok);
      Put (Target, Pos, Limit, Number_Tag, Ok);
      Put16 (Target, Pos, Limit, U16 (Rec.Extent mod U16_Modulus), Ok);
      Put (Target, Pos, Limit, Oid_Tag, Ok);
      Put_Oid (Target, Pos, Limit, Rec.Value, Is_Wide (Rec.Value, Rec.Form), Ok);
   end Write_Object;

   procedure Write_Reference (Rec : Record_Row; Target : in out Byte_Array; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Oid_Record_Size (Rec, Reference_Oid_At))
       and then (if Ok then Spec.Reference_Encodes (Rec, Target, Pos'Old))
       and then (if Ok'Old and then Pos'Old + Spec.Oid_Record_Size (Rec, Reference_Oid_At) <= Limit then Ok)
   is
   begin
      Put_Head (Target, Pos, Limit, Reference_First or Page_Of (Rec.Id), Id_Byte (Rec.Id), Ok);
      Put (Target, Pos, Limit, Reference_Items, Ok);
      Put (Target, Pos, Limit, Oid_Tag, Ok);
      Put_Oid (Target, Pos, Limit, Rec.Value, Is_Wide (Rec.Value, Rec.Form), Ok);
   end Write_Reference;

   procedure Write_Number (Rec : Record_Row; Target : in out Byte_Array; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0
       and then (if Ok then
                   Rec.Extent <= Max_Number_Width
                   and then Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Pair_Len + Big (Rec.Extent))
                   and then Spec.Number_Encodes (Rec, Target, Pos'Old))
       and then (if Ok'Old and then Rec.Extent <= Max_Number_Width and then Pos'Old + Pair_Len + Big (Rec.Extent) <= Limit
                 then Ok)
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
     (Rec : Record_Row; Pool : Byte_Array; Target : in out Byte_Array; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Pool'First = 0 and then Target'First = 0 and then Limit <= Target'Length and then Pos >= 0,
     Post => Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Counted_Head_Len (Rec) + Big (Rec.Extent))
       and then (if Ok then Spec.Counted_Encodes (Rec, Pool, Target, Pos'Old))
       and then (if Ok'Old and then Fits (Pool'Length, Big (Rec.Value), Big (Rec.Extent))
                   and then Pos'Old + Spec.Counted_Head_Len (Rec) + Big (Rec.Extent) <= Limit
                 then Ok)
   is
   begin
      Put_Head (Target, Pos, Limit, Counted_Opcode + Page_Of (Rec.Id), Id_Byte (Rec.Id), Ok);
      case Spec.Length_Width_Of (Rec) is
         when Byte_Width =>
            Put (Target, Pos, Limit, U8 (Rec.Extent mod U8_Modulus), Ok);
         when Half_Width =>
            Put (Target, Pos, Limit, Half_Marker, Ok);
            Put16 (Target, Pos, Limit, U16 (Rec.Extent mod U16_Modulus), Ok);
         when Word_Width =>
            Put (Target, Pos, Limit, Word_Marker, Ok);
            Put32 (Target, Pos, Limit, Rec.Extent, Ok);
      end case;
      Put_Bytes (Target, Pos, Limit, Pool, Big (Rec.Value), Big (Rec.Extent), Ok);
   end Write_Counted;

   procedure Write_Record
     (Rec    : Record_Row;
      Items  : Item_Array;
      Pool   : Byte_Array;
      Target : in out Byte_Array;
      Pos    : in out Big;
      Limit  : Big;
      Ok     : in out Boolean)
   with
     Pre  => Items'First = 0 and then Pool'First = 0 and then Target'First = 0 and then Limit <= Target'Length
       and then Pos >= 0,
     Post => Pos >= 0
       and then (if Ok then
                   Is_Shape (Rec.Shape)
                   and then (if Shape_Of (Rec.Shape) = List then Spec.List_Fits (Rec, Items))
                   and then Wrote (Target'Old, Target, Ok'Old, Ok, Pos'Old, Pos, Spec.Size (Rec, Items))
                   and then Spec.Encodes (Rec, Items, Pool, Target, Pos'Old))
       and then (if Ok'Old and then Lw.Heap_Complete.Rec_Writable (Rec, Items, Pool)
                   and then Pos'Old + Spec.Size (Rec, Items) <= Limit and then Pos'Old <= Margin_Last
                 then Ok)
   is
      Start : constant Big := Pos with Ghost;
      Was   : constant Boolean := Ok with Ghost;
      Fit   : constant Boolean :=
        Was and then Lw.Heap_Complete.Rec_Writable (Rec, Items, Pool) and then Start <= Margin_Last
      with Ghost;
   begin
      if not Is_Shape (Rec.Shape) then
         Ok := False;
         return;
      end if;
      case Shape_Of (Rec.Shape) is
         when Object =>
            Write_Object (Rec, Target, Pos, Limit, Ok);
            pragma Assert (if Ok then Pos = Start + Spec.Size (Rec, Items));
            pragma Assert (if Fit and then Start + Spec.Size (Rec, Items) <= Limit then Ok);
         when List =>
            Write_List (Rec, Items, Target, Pos, Limit, Ok);
            pragma Assert (if Ok then Pos = Start + Spec.Size (Rec, Items));
            pragma Assert (if Fit and then Start + Spec.Size (Rec, Items) <= Limit then Ok);
         when Number =>
            Write_Number (Rec, Target, Pos, Limit, Ok);
            pragma Assert (if Ok then Pos = Start + Spec.Size (Rec, Items));
            pragma Assert (if Fit and then Start + Spec.Size (Rec, Items) <= Limit then Ok);
         when Counted =>
            Write_Counted (Rec, Pool, Target, Pos, Limit, Ok);
            pragma Assert (if Ok then Pos = Start + Spec.Size (Rec, Items));
            pragma Assert (if Fit and then Start + Spec.Size (Rec, Items) <= Limit then Ok);
         when Reference =>
            Write_Reference (Rec, Target, Pos, Limit, Ok);
            pragma Assert (if Ok then Pos = Start + Spec.Size (Rec, Items));
            pragma Assert (if Fit and then Start + Spec.Size (Rec, Items) <= Limit then Ok);
         when Token =>
            Put_Head (Target, Pos, Limit, U8 (Rec.Value mod U8_Modulus), Id_Byte (Rec.Id), Ok);
            pragma Assert (if Ok then Pos = Start + Spec.Size (Rec, Items));
            pragma Assert (if Fit and then Start + Spec.Size (Rec, Items) <= Limit then Ok);
      end case;
      pragma Assert (if Ok then Pos = Start + Spec.Size (Rec, Items));
      pragma Assert (if Ok then Spec.Encodes (Rec, Items, Pool, Target, Start));
   end Write_Record;

   procedure Close_One (Open : Record_Row; Target : in out Byte_Array; Pos : in out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Target'First = 0 and then Ok and then Opens (Open.Shape) and then Limit <= Target'Length
       and then Pos in 0 .. Limit
       and then Pos <= U32_Last,
     Post => Pos >= 0
       and then (if Ok then
                Pos = Pos'Old + Lw.Heap_Complete.Close_Len (Open) and then Pos <= Limit and then Pos <= U32_Last
                and then Kept (Target'Old, Target, Pos'Old, Pos)
                and then (if Closes (Open) then Spec.Close_Encodes (Open, Target, Pos'Old)))
       and then (if Pos'Old + Lw.Heap_Complete.Close_Len (Open) <= Limit
                   and then Pos'Old + Lw.Heap_Complete.Close_Len (Open) <= U32_Last
                 then Ok)
   is
   begin
      if not Has (Open.Form, Unclosed) then
         Put_Head (Target, Pos, Limit, Close_First or Page_Of (Open.Id), Id_Byte (Open.Id), Ok);
         if not Ok or else Pos > U32_Last or else Pos > Limit then
            Ok := False;
         end if;
      end if;
   end Close_One;

   procedure Close_Kept (Open : Record_Row; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big; From : Big; To : Big) with
     Ghost,
     Always_Terminates,
     Pre  => B1'First = 0 and then B2'First = 0 and then Kept (B1, B2, From, To)
       and then (if Closes (Open) then Spec.Close_Encodes (Open, B1, At_Offset))
       and then (if Closes (Open) then At_Offset + Pair_Len <= From),
     Post => (if Closes (Open) then Spec.Close_Encodes (Open, B2, At_Offset))
   is
   begin
      if Closes (Open) then
         pragma Assert (B2 (At_Offset) = B1 (At_Offset) and then B2 (At_Offset + 1) = B1 (At_Offset + 1));
      end if;
   end Close_Kept;

   procedure Pop
     (Records : Record_Array;
      First   : Big;
      K       : Big;
      Scopes  : U32_Array;
      Depth   : in out Big;
      Target  : in out Byte_Array;
      Pos     : in out Big;
      Limit   : Big;
      Ok      : in out Boolean)
   with
     Pre                => Records'First = 0 and then Scopes'First = 0 and then Target'First = 0
       and then Limit <= Target'Length and then Pos in 0 .. Limit and then Pos <= U32_Last
       and then First <= Records'Length and then Stack_Ok (Records, First, Scopes, Depth),
     Post               => Stack_Ok (Records, First, Scopes, Depth'Old)
       and then Depth in 0 .. Depth'Old and then Stack_Ok (Records, First, Scopes, Depth) and then Pos >= 0
       and then Top_Of (Scopes, Depth'Old, First) in First - 1 .. Records'Length - 1
       and then (if Ok then
                   Pos <= Limit
                   and then Pos = Pos'Old + Pops_Len (Records, First, Top_Of (Scopes, Depth'Old, First), K)
                   and then Kept (Target'Old, Target, Pos'Old, Pos)
                   and then Pops_Encode (Records, First, Top_Of (Scopes, Depth'Old, First), K, Target, Pos'Old)
                   and then Top_Of (Scopes, Depth, First)
                            = Inner (Records, First, Top_Of (Scopes, Depth'Old, First), K))
       and then (if Ok'Old
                   and then Pos'Old + Pops_Len (Records, First, Top_Of (Scopes, Depth'Old, First), K) <= Limit
                   and then Pos'Old + Pops_Len (Records, First, Top_Of (Scopes, Depth'Old, First), K) <= U32_Last
                 then Ok),
     Subprogram_Variant => (Decreases => Depth)
   is
      T            : Big;
      Before_Close : Byte_Array (Target'Range) with Ghost;
      Start        : Big with Ghost;
   begin
      if Depth > 0 then
         pragma Assert (Big (Scopes (Depth - 1)) in First .. Records'Length - 1);
      end if;
      pragma Assert (Top_Of (Scopes, Depth, First) in First - 1 .. Records'Length - 1);
      if not Ok or else Depth = 0 then
         pragma Assert (if Ok then Pops_Encode (Records, First, Top_Of (Scopes, Depth, First), K, Target, Pos));
         return;
      end if;
      T := Big (Scopes (Depth - 1));
      pragma Assert (Top_Of (Scopes, Depth, First) = T);
      if Big (Records (T).Scope_End) > K then
         pragma Assert (Pops_Len (Records, First, T, K) = 0);
         pragma Assert (Pops_Encode (Records, First, T, K, Target, Pos));
         return;
      end if;
      Depth := Depth - 1;
      pragma Assert (Top_Of (Scopes, Depth, First) = Up (Records, First, T));
      pragma Assert
        (Pops_Len (Records, First, T, K)
         = (if Closes (Records (T)) then Pair_Len else 0) + Pops_Len (Records, First, Up (Records, First, T), K));
      pragma Assert (not Live (Records (T), K));
      Before_Close := Target;
      Start := Pos;
      Close_One (Records (T), Target, Pos, Limit, Ok);
      if not Ok then
         return;
      end if;
      declare
         Mid   : constant Big := Pos with Ghost;
         Inner_Before : constant Byte_Array := Target with Ghost;
      begin
         Pop (Records, First, K, Scopes, Depth, Target, Pos, Limit, Ok);
         if Ok then
            Kept_Join (Before_Close, Inner_Before, Target, Start, Mid, Pos);
            Close_Kept (Records (T), Inner_Before, Target, Start, Mid, Pos);
            pragma Assert (Pops_Encode (Records, First, Up (Records, First, T), K, Target, Mid));
            pragma Assert (Pos = Mid + Pops_Len (Records, First, Up (Records, First, T), K));
         end if;
      end;
      pragma Assert
        (Pops_Len (Records, First, T, K)
         = (if Closes (Records (T)) then Pair_Len else 0) + Pops_Len (Records, First, Up (Records, First, T), K));
      pragma Assert (Inner (Records, First, T, K) = Inner (Records, First, Up (Records, First, T), K));
      pragma Assert (if Ok then Pops_Encode (Records, First, T, K, Target, Start));
      pragma Assert (if Ok then Pos = Start + Pops_Len (Records, First, T, K));
   end Pop;

   procedure Push (Records : Record_Array; First : Big; I : Big; Scopes : in out U32_Array; Depth : in out Big) with
     Pre  => Records'First = 0 and then Scopes'First = 0 and then Stack_Ok (Records, First, Scopes, Depth)
       and then Depth < Scopes'Length
       and then I in First .. Records'Length - 1 and then Opens (Records (I).Shape)
       and then Up (Records, First, I) = Top_Of (Scopes, Depth, First),
     Post => Depth = Depth'Old + 1 and then Stack_Ok (Records, First, Scopes, Depth)
       and then Top_Of (Scopes, Depth, First) = I
   is
      Held : constant U32_Array := Scopes with Ghost;
   begin
      Scopes (Depth) := U32 (I);
      Depth := Depth + 1;
      pragma Assert (for all D in 0 .. Depth - 2 => Scopes (D) = Held (D));
   end Push;

   procedure Tail_Encodes
     (Records    : Record_Array;
      First      : Big;
      Last       : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span;
      Before_Pop : Byte_Array;
      After_Pop  : Byte_Array;
      Final      : Byte_Array;
      At_Offset  : Big;
      Start      : Big;
      Popped     : Big;
      Len        : Big;
      Stop       : Big)
   with
     Ghost,
     Always_Terminates,
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then Before_Pop'First = 0
       and then After_Pop'First = 0 and then Final'First = 0 and then First >= 0
       and then Last in First .. Records'Length and then At_Offset in 0 .. U32_Last
       and then Len in Length_Word .. U32_Last and then Fits (Final'Length, At_Offset, Len)
       and then Stop = At_Offset + Len
       and then Before_Pop'Length = Final'Length and then After_Pop'Length = Final'Length
       and then Start = At_Offset + Before (Records, First, Items, Last)
       and then Popped = Start + Pops_Len (Records, First, Last - 1, Last)
       and then Popped = At_Offset + Tail_At (Records, First, Items, Last)
       and then Tail_At (Records, First, Items, Last) + Big (Tail.Len) = Len
       and then Upto (Records, First, Items, Pool, Last, Before_Pop, At_Offset)
       and then Length_Encodes (Has_Length, Length_Dev, Pool, Before_Pop, At_Offset, Len)
       and then Pops_Encode (Records, First, Last - 1, Last, After_Pop, Start)
       and then Inner (Records, First, Last - 1, Last) = First - 1
       and then Kept (Before_Pop, After_Pop, Start, Popped)
       and then Kept (After_Pop, Final, Popped, Stop)
       and then Fits (Pool'Length, Big (Tail.First), Big (Tail.Len))
       and then Fits (Final'Length, Popped, Big (Tail.Len))
       and then Same (Final, Popped, Pool, Big (Tail.First), Big (Tail.Len)),
     Post => Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, Final, At_Offset, Len)
       and then Pops_Encode (Records, First, Last - 1, Last, Final, At_Offset + Before (Records, First, Items, Last))
       and then Kept (Before_Pop, Final, Start, Stop)
   is
   begin
      Kept_Join (Before_Pop, After_Pop, Final, Start, Popped, Stop);
      Kept_Same (Before_Pop, Final, Start, Stop, At_Offset, Before (Records, First, Items, Last));
      Upto_Bytes (Records, First, Items, Pool, Last, Before_Pop, Final, At_Offset);
      Kept_Same (After_Pop, Final, Popped, Stop, Start, Pops_Len (Records, First, Last - 1, Last));
      Pops_Bytes (Records, First, Last - 1, Last, After_Pop, Final, Start);
      Kept_Same (Before_Pop, Final, Start, Stop, At_Offset, Length_Word);
      Length_Bytes (Has_Length, Length_Dev, Pool, Before_Pop, Final, At_Offset, Len);
   end Tail_Encodes;

   function Written
     (Records    : Record_Array;
      First      : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Target     : Byte_Array;
      At_Offset  : Big;
      Len        : Big;
      I          : Big) return Boolean
   is
     (Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then Target'First = 0
       and then Length_Encodes (Has_Length, Length_Dev, Pool, Target, At_Offset, Len)
      and then Upto (Records, First, Items, Pool, I, Target, At_Offset))
   with
     Ghost,
     Pre => First >= 0 and then I in First .. Records'Length and then At_Offset in 0 .. U32_Last
       and then Len >= Length_Word;

   function Stacked (Records : Record_Array; First : Big; Scopes : U32_Array; Depth : Big; I : Big) return Boolean is
     (Records'First = 0 and then Scopes'First = 0 and then Stack_Ok (Records, First, Scopes, Depth)
       and then Top_Of (Scopes, Depth, First) = Top (Records, First, I - 1)
      and then Depth <= I - First)
   with
     Ghost,
     Pre => First >= 0 and then I in First .. Records'Length;

   procedure Upto_Snoc
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; J : Big; B : Byte_Array; Base : Big; At_Rec : Big)
   with
     Ghost,
     Always_Terminates,
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B'First = 0
       and then First >= 0 and then J in First + 1 .. Records'Length and then Base in 0 .. U32_Last
       and then Upto (Records, First, Items, Pool, J - 1, B, Base)
       and then Pops_Encode (Records, First, J - 2, J - 1, B, Base + Before (Records, First, Items, J - 1))
       and then At_Rec = Base + Rec_At (Records, First, Items, J - 1)
       and then Spec.Encodes (Records (J - 1), Items, Pool, B, At_Rec),
     Post => Upto (Records, First, Items, Pool, J, B, Base)
   is
   begin
      null;
   end Upto_Snoc;

   procedure Close_Scopes
     (Records : Record_Array;
      First   : Big;
      I       : Big;
      Scopes  : U32_Array;
      Depth   : in out Big;
      Target  : in out Byte_Array;
      Pos     : in out Big;
      Limit   : Big;
      Ok      : in out Boolean)
   with
     Pre  => Records'First = 0 and then Scopes'First = 0 and then Target'First = 0 and then Ok and then First >= 0
       and then I in First .. Records'Length
       and then Stacked (Records, First, Scopes, Depth, I) and then Limit <= Target'Length
       and then Pos in 0 .. Limit and then Pos <= U32_Last,
     Post => Stack_Ok (Records, First, Scopes, Depth) and then Depth <= Depth'Old and then Pos >= 0
       and then (if Ok then
                   Pos <= Limit and then Pos = Pos'Old + Pops_Len (Records, First, I - 1, I)
                   and then Kept (Target'Old, Target, Pos'Old, Pos)
                   and then Pops_Encode (Records, First, I - 1, I, Target, Pos'Old)
                   and then Top_Of (Scopes, Depth, First) = Inner (Records, First, I - 1, I))
       and then (if Pos'Old + Pops_Len (Records, First, I - 1, I) <= Limit
                   and then Pos'Old + Pops_Len (Records, First, I - 1, I) <= U32_Last
                 then Ok)
   is
      Start : constant Big := Pos with Ghost;
   begin
      Lw.Heap_Complete.Pops_Top (Records, First, I);
      Pop (Records, First, I, Scopes, Depth, Target, Pos, Limit, Ok);
      pragma Assert
        (if Ok then
           Pops_Encode (Records, First, I - 1, I, Target, Start)
           = Pops_Encode (Records, First, Top (Records, First, I - 1), I, Target, Start));
   end Close_Scopes;

   procedure Upto_Step
     (Records    : Record_Array;
      First      : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      At_Offset  : Big;
      Len        : Big;
      I          : Big;
      Before_Pop : Byte_Array;
      After_Pop  : Byte_Array;
      Final      : Byte_Array;
      Start      : Big;
      Popped     : Big;
      Pos        : Big)
   with
     Ghost,
     Always_Terminates,
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then Before_Pop'First = 0
       and then After_Pop'First = 0 and then Final'First = 0 and then First >= 0
       and then I in First .. Records'Length - 1 and then At_Offset in 0 .. U32_Last
       and then Len in Length_Word .. U32_Last and then Fits (Final'Length, At_Offset, Len)
       and then Start = At_Offset + Before (Records, First, Items, I)
       and then Written (Records, First, Items, Pool, Has_Length, Length_Dev, Before_Pop, At_Offset, Len, I)
       and then Popped = Start + Pops_Len (Records, First, I - 1, I)
       and then Popped = At_Offset + Rec_At (Records, First, Items, I)
       and then Kept (Before_Pop, After_Pop, Start, Popped)
       and then Pops_Encode (Records, First, I - 1, I, After_Pop, Start)
       and then Kept (After_Pop, Final, Popped, Pos)
       and then Spec.Encodes (Records (I), Items, Pool, Final, Popped)
       and then Pos = Popped + Size_Of (Records (I), Items)
       and then Pos <= At_Offset + Len,
     Post => Written (Records, First, Items, Pool, Has_Length, Length_Dev, Final, At_Offset, Len, I + 1)
       and then Kept (Before_Pop, Final, Start, Pos)
   is
   begin
      Kept_Join (Before_Pop, After_Pop, Final, Start, Popped, Pos);
      Kept_Same (Before_Pop, Final, Start, Pos, At_Offset, Before (Records, First, Items, I));
      Upto_Bytes (Records, First, Items, Pool, I, Before_Pop, Final, At_Offset);
      Kept_Same (After_Pop, Final, Popped, Pos, Start, Pops_Len (Records, First, I - 1, I));
      Pops_Bytes (Records, First, I - 1, I, After_Pop, Final, Start);
      Kept_Same (Before_Pop, Final, Start, Pos, At_Offset, Length_Word);
      Length_Bytes (Has_Length, Length_Dev, Pool, Before_Pop, Final, At_Offset, Len);
      Upto_Snoc (Records, First, Items, Pool, I + 1, Final, At_Offset, Popped);
   end Upto_Step;

   procedure Write_Step
     (Records    : Record_Array;
      First      : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Scopes     : in out U32_Array;
      Depth      : in out Big;
      Target     : in out Byte_Array;
      At_Offset  : Big;
      Len        : Big;
      I          : Big;
      Pos        : in out Big;
      Ok         : in out Boolean)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then Scopes'First = 0
       and then Target'First = 0 and then Ok and then First >= 0 and then I in First .. Records'Length - 1
       and then At_Offset in 0 .. U32_Last
       and then Len in Length_Word .. U32_Last and then Fits (Target'Length, At_Offset, Len)
       and then Pos = At_Offset + Before (Records, First, Items, I) and then Pos <= At_Offset + Len
       and then Pos <= U32_Last
       and then Written (Records, First, Items, Pool, Has_Length, Length_Dev, Target, At_Offset, Len, I)
       and then Stacked (Records, First, Scopes, Depth, I),
     Post => (if Ok then
                Pos = At_Offset + Before (Records, First, Items, I + 1) and then Pos in Pos'Old .. At_Offset + Len
                and then Pos <= U32_Last
                and then Written (Records, First, Items, Pool, Has_Length, Length_Dev, Target, At_Offset, Len, I + 1)
                and then Stacked (Records, First, Scopes, Depth, I + 1)
                and then Kept (Target'Old, Target, Pos'Old, Pos))
       and then (if Rec_At (Records, First, Items, I) <= Len and then Before (Records, First, Items, I + 1) <= Len
                   and then Lw.Heap_Complete.Rec_Writable (Records (I), Items, Pool)
                   and then At_Offset + Len <= Margin_Last and then Depth'Old < Scopes'Length
                 then Ok)
   is
      Limit      : constant Big := At_Offset + Len;
      Rec        : constant Record_Row := Records (I);
      Start      : constant Big := Pos with Ghost;
      Before_Pop : constant Byte_Array (Target'Range) := Target with Ghost;
      After_Pop  : Byte_Array (Target'Range) with Ghost;
      Popped     : Big with Ghost;
   begin
      Close_Scopes (Records, First, I, Scopes, Depth, Target, Pos, Limit, Ok);
      if not Ok then
         return;
      end if;
      After_Pop := Target;
      Popped := Pos;
      pragma Assert (Pos = At_Offset + Rec_At (Records, First, Items, I));
      Write_Record (Rec, Items, Pool, Target, Pos, Limit, Ok);
      if not Ok or else Pos > Limit or else Pos > U32_Last then
         Ok := False;
         return;
      end if;
      pragma Assert (Size_Of (Rec, Items) = Spec.Size (Rec, Items));
      pragma Assert (Pos = At_Offset + Before (Records, First, Items, I + 1));
      Upto_Step
        (Records, First, Items, Pool, Has_Length, Length_Dev, At_Offset, Len, I, Before_Pop, After_Pop, Target, Start,
         Popped, Pos);
      if Opens (Rec.Shape) then
         if Depth >= Scopes'Length then
            Ok := False;
            return;
         end if;
         Push (Records, First, I, Scopes, Depth);
      end if;
   end Write_Step;

   procedure Write_Length
     (Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Target     : in out Byte_Array;
      At_Offset  : Big;
      Len        : Big;
      Pos        : out Big;
      Ok         : out Boolean)
   with
     Pre  => Pool'First = 0 and then Target'First = 0 and then At_Offset in 0 .. U32_Last
       and then Len in Length_Word .. U32_Last
       and then Fits (Target'Length, At_Offset, Len),
     Post => (if Ok then
                Pos = At_Offset + Length_Word and then Kept (Target'Old, Target, At_Offset, Pos)
                and then Length_Encodes (Has_Length, Length_Dev, Pool, Target, At_Offset, Len))
       and then (if (if Has_Length then
                       Big (Length_Dev.Len) = Length_Word
                       and then Fits (Pool'Length, Big (Length_Dev.First), Length_Word))
                 then Ok)
   is
   begin
      Pos := At_Offset;
      Ok := True;
      if Has_Length then
         if Length_Dev.Len /= Length_Word then
            Ok := False;
            return;
         end if;
         Put_Bytes (Target, Pos, At_Offset + Len, Pool, Big (Length_Dev.First), Length_Word, Ok);
      else
         Put32 (Target, Pos, At_Offset + Len, U32 ((Len - Length_Word) mod 2 ** 32), Ok);
      end if;
   end Write_Length;

   procedure Finish_Body
     (Records    : Record_Array;
      First      : Big;
      Last       : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Tail       : Span;
      Length_Dev : Span;
      Has_Length : Boolean;
      Scopes     : U32_Array;
      Depth      : Big;
      Target     : in out Byte_Array;
      At_Offset  : Big;
      Len        : Big;
      Pos        : Big;
      Ok         : in out Boolean)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then Scopes'First = 0
       and then Target'First = 0 and then Ok and then First >= 0 and then Last in First .. Records'Length
       and then At_Offset in 0 .. U32_Last
       and then Len in Length_Word .. U32_Last and then Fits (Target'Length, At_Offset, Len)
       and then Pos = At_Offset + Before (Records, First, Items, Last) and then Pos <= At_Offset + Len
       and then Pos <= U32_Last
       and then Written (Records, First, Items, Pool, Has_Length, Length_Dev, Target, At_Offset, Len, Last)
       and then Stacked (Records, First, Scopes, Depth, Last),
     Post => (if Ok then
                Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, Target, At_Offset, Len)
                and then Pops_Encode (Records, First, Last - 1, Last, Target, At_Offset + Before (Records, First, Items, Last))
                and then Kept (Target'Old, Target, Pos, At_Offset + Len))
       and then (if At_Offset + Len <= U32_Last and then Inner (Records, First, Last - 1, Last) = First - 1
                   and then Tail_At (Records, First, Items, Last) + Big (Tail.Len) = Len
                   and then Fits (Pool'Length, Big (Tail.First), Big (Tail.Len))
                 then Ok)
   is
      Limit      : constant Big := At_Offset + Len;
      D          : Big := Depth;
      P          : Big := Pos;
      Before_Pop : constant Byte_Array (Target'Range) := Target with Ghost;
      After_Pop  : Byte_Array (Target'Range) with Ghost;
      Popped     : Big with Ghost;
      Admits     : constant Boolean :=
        At_Offset + Len <= U32_Last and then Inner (Records, First, Last - 1, Last) = First - 1
        and then Tail_At (Records, First, Items, Last) + Big (Tail.Len) = Len
        and then Fits (Pool'Length, Big (Tail.First), Big (Tail.Len))
      with Ghost;
   begin
      pragma Assert
        (if Admits then Pos + Pops_Len (Records, First, Last - 1, Last) = At_Offset + Tail_At (Records, First, Items, Last));
      Close_Scopes (Records, First, Last, Scopes, D, Target, P, Limit, Ok);
      pragma Assert (if Admits then Ok and then Top_Of (Scopes, D, First) = First - 1);
      pragma Assert (if Admits then D = 0);
      if not Ok or else D /= 0 then
         Ok := False;
         return;
      end if;
      pragma Assert (Inner (Records, First, Last - 1, Last) = First - 1);
      After_Pop := Target;
      Popped := P;
      pragma Assert (Popped = At_Offset + Tail_At (Records, First, Items, Last));
      pragma Assert (if Admits then Big (Tail.Len) <= Limit - P);
      Put_Bytes (Target, P, Limit, Pool, Big (Tail.First), Big (Tail.Len), Ok);
      pragma Assert (if Ok then Same (Target, Popped, Pool, Big (Tail.First), Big (Tail.Len)));
      pragma Assert (if Admits then Ok and then P = Limit);
      if not Ok or else P /= Limit then
         Ok := False;
         return;
      end if;
      pragma Assert (Before_Pop'First = 0 and then After_Pop'First = 0 and then Target'First = 0);
      Tail_Encodes
        (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, Before_Pop, After_Pop, Target, At_Offset, Pos,
         Popped, Len, P);
   end Finish_Body;

   procedure Write_Body
     (Records    : Record_Array;
      First      : Big;
      Count      : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Tail       : Span;
      Length_Dev : Span;
      Has_Length : Boolean;
      Scopes     : in out U32_Array;
      Target     : in out Byte_Array;
      At_Offset  : Big;
      Len        : Big;
      Ok         : out Boolean)
   is
      Last        : Big;
      I           : Big;
      Pos         : Big;
      Depth       : Big := 0;
      Start       : Big with Ghost;
      Before_Step : Byte_Array (Target'Range) with Ghost;
      Original    : constant Byte_Array := Target with Ghost;
      W           : constant Boolean :=
        First <= Records'Length - Count
        and then Lw.Heap_Complete.Writable
                   (Records, First, First + Count, Items, Pool, Has_Length, Length_Dev, Tail, Len)
        and then At_Offset + Len <= Margin_Last and then Count <= Scopes'Length
      with Ghost;

      procedure Step_Facts (I : Big) with
        Ghost,
        Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0
          and then First >= 0 and then Count >= 0 and then First <= Records'Length - Count and then Last = First + Count
          and then I in First .. Last - 1,
        Post => (if W then
                   Rec_At (Records, First, Items, I) <= Len and then Before (Records, First, Items, I + 1) <= Len
                   and then Lw.Heap_Complete.Rec_Writable (Records (I), Items, Pool))
      is
      begin
         if W then
            Lw.Heap_Complete.Before_Mono (Records, First, Items, I, Last);
            Lw.Heap_Complete.Before_Mono (Records, First, Items, I + 1, Last);
            pragma Assert (Before (Records, First, Items, Last) <= Tail_At (Records, First, Items, Last));
         end if;
      end Step_Facts;
   begin
      Ok := Len >= Length_Word and then Len <= U32_Last and then At_Offset <= U32_Last
        and then First <= Records'Length - Count;
      if not Ok then
         return;
      end if;
      Last := First + Count;
      Write_Length (Pool, Has_Length, Length_Dev, Target, At_Offset, Len, Pos, Ok);
      pragma Assert (if W then Ok);
      if not Ok then
         return;
      end if;
      pragma Assert (Pos = At_Offset + Before (Records, First, Items, First));
      pragma Assert (Written (Records, First, Items, Pool, Has_Length, Length_Dev, Target, At_Offset, Len, First));
      pragma Assert (Stacked (Records, First, Scopes, Depth, First));
      I := First;
      while I < Last loop
         pragma Loop_Invariant (I >= First);
         pragma Loop_Invariant (Ok and then Pos = At_Offset + Before (Records, First, Items, I));
         pragma Loop_Invariant (Pos <= At_Offset + Len and then Pos <= U32_Last);
         pragma Loop_Invariant (Written (Records, First, Items, Pool, Has_Length, Length_Dev, Target, At_Offset, Len, I));
         pragma Loop_Invariant (Stacked (Records, First, Scopes, Depth, I));
         pragma Loop_Invariant (Kept (Original, Target, At_Offset, Pos));
         pragma Loop_Variant (Increases => I);
         Step_Facts (I);
         Start := Pos;
         Before_Step := Target;
         Write_Step (Records, First, Items, Pool, Has_Length, Length_Dev, Scopes, Depth, Target, At_Offset, Len, I, Pos, Ok);
         pragma Assert (if W then Ok);
         exit when not Ok;
         Kept_Join (Original, Before_Step, Target, At_Offset, Start, Pos);
         I := I + 1;
      end loop;
      if not Ok then
         return;
      end if;
      pragma Assert (Pos = At_Offset + Before (Records, First, Items, I));
      pragma Assert (I = Last);
      Start := Pos;
      Before_Step := Target;
      pragma Assert (Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then Scopes'First = 0);
      Finish_Body
        (Records, First, Last, Items, Pool, Tail, Length_Dev, Has_Length, Scopes, Depth, Target, At_Offset, Len, Pos, Ok);
      pragma Assert (if W then Ok);
      if not Ok then
         return;
      end if;
      Kept_Join (Original, Before_Step, Target, At_Offset, Start, At_Offset + Len);
   end Write_Body;

end Lw.Heap_Write;
