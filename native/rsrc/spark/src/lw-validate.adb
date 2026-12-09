with Lw.Sorting;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Row_Places;  use Lw.Row_Places;

package body Lw.Validate is

   Max_Name : constant := 255;
   Max_Binary : constant U8 := 1;
   Set : constant U8 := 1;
   Clear : constant U8 := 0;
   Row_Shift : constant := 2 ** 32;

   function Row_Of (Row : Big) return U32 is (U32 (Row mod 2 ** 32));

   function At_Field (T : Table_Id; Field : Natural; Row : Big; Broken : Rule) return Refusal is
     ((Table => Code (T), Field => U16 (Field mod 2 ** 16), Row => Row_Of (Row), Rule => U32 (Code (Broken))));

   function On_Section (F : Section_Field; Row : Big; Broken : Rule) return Refusal is
     (At_Field (T_Section, Section_Field'Pos (F), Row, Broken));

   function On_Deviation (F : Deviation_Field; Row : Big) return Refusal is
     (At_Field (T_Deviation, Deviation_Field'Pos (F), Row, Deviation_Target));

   function On_Record (F : Record_Field; Row : Big; Broken : Rule) return Refusal is
     (At_Field (T_Record, Record_Field'Pos (F), Row, Broken));

   procedure Clear_All (Flags : in out Byte_Array; Count : Big) with
     Pre => Flags'First = 0 and then Count in 0 .. Flags'Length
   is
   begin
      for I in 0 .. Count - 1 loop
         Flags (I) := Clear;
      end loop;
   end Clear_All;

   procedure Mark_Repeats (Order : in out U32_Array; Key : U64_Array; Count : Big; Flags : in out Byte_Array) with
     Pre => Order'First = 0 and then Key'First = 0 and then Flags'First = 0 and then Count in 0 .. Order'Length
       and then Count <= Key'Length and then Count <= Flags'Length
   is
   begin
      if Count = 0 then
         return;
      end if;
      Sorting.Sort (Order, Key, Count);
      for K in 1 .. Count - 1 loop
         if Big (Order (K)) < Count and then Big (Order (K - 1)) < Count
           and then Key (Big (Order (K))) = Key (Big (Order (K - 1)))
         then
            Flags (Big (Order (K))) := Set;
         end if;
      end loop;
   end Mark_Repeats;

   procedure Check_Sections
     (Inner_Count : Big; Sections : Section_Array; Opaques : Opaque_Array; Heaps : Heap_Array; Order : in out U32_Array;
      Key : in out U64_Array; Tag_Dup, Data_Seen, Name_Seen, Heap_Owned, Opaque_Owned : in out Byte_Array;
      Refused : out Boolean; Why : out Refusal)
   with
     Pre => Sections'First = 0 and then Heaps'First = 0 and then Order'First = 0 and then Key'First = 0
       and then Tag_Dup'First = 0 and then Data_Seen'First = 0 and then Name_Seen'First = 0
       and then Heap_Owned'First = 0 and then Opaque_Owned'First = 0 and then Sections'Length <= Order'Length
       and then Sections'Length <= Key'Length
       and then Sections'Length <= Tag_Dup'Length and then Sections'Length <= Data_Seen'Length
       and then Sections'Length <= Name_Seen'Length and then Heaps'Length <= Heap_Owned'Length
       and then Opaques'Length <= Opaque_Owned'Length
   is
      N      : constant Big := Sections'Length;
      Named  : Big := 0;
      S      : Section_Row;
      Slot   : Big;
      Owner  : Big;
   begin
      Refused := True;
      Why := No_Refusal;
      if N = 0 then
         Why := On_Section (F_Tag, 0, Block_Order);
         return;
      end if;
      Clear_All (Tag_Dup, N);
      Clear_All (Data_Seen, N);
      Clear_All (Name_Seen, N);
      Clear_All (Heap_Owned, Heaps'Length);
      Clear_All (Opaque_Owned, Opaques'Length);
      for R in 0 .. N - 1 loop
         pragma Loop_Invariant (Named <= R);
         if R = 0 or else Sections (R - 1).Tag /= Sections (R).Tag then
            Key (R) := U64 (Sections (R).Tag);
         else
            Key (R) := Row_Shift + U64 (R);
         end if;
         if Sections (R).Name_Order /= None then
            Named := Named + 1;
         end if;
      end loop;
      Mark_Repeats (Order, Key, N, Tag_Dup);
      for R in 0 .. N - 1 loop
         S := Sections (R);
         if Tag_Dup (R) = Set then
            Why := On_Section (F_Tag, R, Block_Order);
            return;
         end if;
         Slot := Big (S.Data_Order);
         if Slot >= N or else Data_Seen (Slot) = Set then
            Why := On_Section (F_Data_Order, R, Rules.Data_Order);
            return;
         end if;
         Data_Seen (Slot) := Set;
         if S.Name_Order = None then
            if S.Name.Len /= 0 then
               Why := On_Section (F_Name, R, Rules.Name_Order);
               return;
            end if;
         else
            Slot := Big (S.Name_Order);
            if Slot >= Named or else Slot >= N or else Name_Seen (Slot) = Set then
               Why := On_Section (F_Name_Order, R, Rules.Name_Order);
               return;
            end if;
            if S.Name.Len > Max_Name then
               Why := On_Section (F_Name, R, Rules.Name_Order);
               return;
            end if;
            Name_Seen (Slot) := Set;
         end if;
         if S.Compressed > U16 (Max_Binary) then
            Why := On_Section (F_Compressed, R, Section_Body);
            return;
         end if;
         Owner := Big (S.Head);
         if S.Body_Table = Code (T_Heap) then
            if Owner >= Heaps'Length or else Heap_Owned (Owner) = Set or else Big (Heaps (Owner).Section) /= R then
               Why := On_Section (F_Body, R, Section_Body);
               return;
            end if;
            Heap_Owned (Owner) := Set;
         elsif S.Body_Table = Code (T_Opaque) then
            if Owner >= Opaques'Length or else Opaque_Owned (Owner) = Set then
               Why := On_Section (F_Body, R, Section_Body);
               return;
            end if;
            Opaque_Owned (Owner) := Set;
         elsif S.Body_Table = Code (T_File) then
            if Owner >= Inner_Count then
               Why := On_Section (F_Body, R, Section_Body);
               return;
            end if;
         elsif S.Body_Table = Code (T_Type_Pool) or else S.Body_Table = Code (T_Type_Map)
           or else S.Body_Table = Code (T_Heap_Types) or else S.Body_Table = Code (T_Link_List)
           or else S.Body_Table = Code (T_Data_Space)
           or else (S.Body_Table in Code (T_Text_Block) .. Code (T_Directory)
                    and then S.Body_Table /= Code (T_Number_Record) and then S.Body_Table /= Code (T_Font)
                    and then S.Body_Table /= Code (T_Picture_Chunk) and then S.Body_Table /= Code (T_Code_Region)
                    and then S.Body_Table /= Code (T_Code_Import) and then S.Body_Table /= Code (T_Code_Fixup)
                    and then S.Body_Table /= Code (T_Tag_Entry) and then S.Body_Table /= Code (T_Icon_Edit)
                    and then S.Body_Table /= Code (T_Icon_Layer) and then S.Body_Table /= Code (T_Metafile_Record))
         then
            null;
         else
            Why := On_Section (F_Body_Table, R, Section_Body);
            return;
         end if;
      end loop;
      for H in Big range 0 .. Heaps'Length - 1 loop
         if Heap_Owned (H) /= Set then
            Why := At_Field (T_Heap, Heap_Field'Pos (F_Section), H, Section_Body);
            return;
         end if;
      end loop;
      for O in Big range 0 .. Opaques'Length - 1 loop
         if Opaque_Owned (O) /= Set then
            Why := At_Field (T_Opaque, Opaque_Field'Pos (F_Bytes), O, Section_Body);
            return;
         end if;
      end loop;
      Refused := False;
   end Check_Sections;

   procedure Check_Deviations
     (File_Count, Sections, Heaps, Types, Link_Lists : Big; Deviations : Deviation_Array; Order : in out U32_Array;
      Key : in out U64_Array; Dev_Dup : in out Byte_Array; Refused : out Boolean; Why : out Refusal)
   with
     Pre => Deviations'First = 0 and then Order'First = 0 and then Key'First = 0 and then Dev_Dup'First = 0
       and then Deviations'Length <= Order'Length and then Deviations'Length <= Key'Length
       and then Deviations'Length <= Dev_Dup'Length
   is
      M       : constant Big := Deviations'Length;
      D       : Deviation_Row;
      Broken  : Rule;
      Against : Table_Id;
      Rows_Of : Big;
   begin
      Refused := True;
      Why := No_Refusal;
      Clear_All (Dev_Dup, M);
      for I in 0 .. M - 1 loop
         Key (I) := U64 (Deviations (I).Rule) * Row_Shift + U64 (Deviations (I).Row);
      end loop;
      Mark_Repeats (Order, Key, M, Dev_Dup);
      for I in 0 .. M - 1 loop
         D := Deviations (I);
         if not Is_Rule (D.Rule) or else Of_Code (D.Rule) not in Deviation_Rule then
            Why := On_Deviation (F_Rule, I);
            return;
         end if;
         Broken := Of_Code (D.Rule);
         Against := Target (Broken);
         if D.Table /= Code (Against) then
            Why := On_Deviation (F_Table, I);
            return;
         end if;
         Rows_Of :=
           (case Against is
              when T_File => File_Count,
              when T_Section => Sections,
              when T_Heap => Heaps,
              when T_Type => Types,
              when others => Link_Lists);
         if Big (D.Row) >= Rows_Of then
            Why := On_Deviation (F_Row, I);
            return;
         end if;
         if Fixed_Len (Broken) and then D.Content.Len /= Deviation_Len (Broken) then
            Why := On_Deviation (F_Bytes, I);
            return;
         end if;
         if Dev_Dup (I) = Set then
            Why := On_Deviation (F_Rule, I);
            return;
         end if;
      end loop;
      Refused := False;
   end Check_Deviations;

   function Allowed (S : Shape; Encoding : Stream_Encoding) return U8 is
     (case S is
        when Object =>
          (if Encoding = C_Encoding then Bit (Bare_Oid) + Bit (Void_Oid) else Bit (Wide_Oid)) + Bit (Unclosed),
        when List => Bit (Short_List) + Bit (Unclosed),
        when Number => Bit (Flag_Set),
        when Counted => Bit (Long_Length) + Bit (Opcode),
        when Reference => (if Encoding = C_Encoding then Bit (Bare_Oid) + Bit (Void_Oid) else Bit (Wide_Oid)),
        when Token => 0);

   function Byte_Range (Width : U32) return U32 is (2 ** Natural (8 * Width)) with
     Pre => Width < 4;

   procedure Record_Form
     (Rec : Record_Row; Item_Count : Big; Pool_Len : Big; Encoding : Stream_Encoding; Bad : out Boolean;
      Field : out Record_Field)
   with
     Post => (if not Bad and then Rec.Shape = Code (List) then Big (Rec.Value) + Big (Rec.Extent) <= Item_Count
                and then (Has (Rec.Form, Short_List) or else Rec.Extent >= 1))
   is
      Form : constant U8 := Rec.Form;
      Page : constant U8 := Page_Of (Rec.Id);
      S    : Shape;
   begin
      Bad := True;
      Field := F_Id;
      if Rec.Id > Max_Id then
         return;
      end if;
      Field := F_Shape;
      if not Is_Shape (Rec.Shape) then
         return;
      end if;
      S := Shape_Of (Rec.Shape);
      Field := F_Form;
      if (Form and not Allowed (S, Encoding)) /= 0 then
         return;
      end if;
      if Encoding = C_Encoding and then S in Object | Reference then
         if Has (Form, Bare_Oid) = Has (Form, Void_Oid) then
            return;
         end if;
         if Rec.Value /= 0 then
            Field := F_Value;
            return;
         end if;
      end if;
      case S is
         when Object =>
            if Rec.Extent > Max_Class then
               Field := F_Extent;
               return;
            end if;
            if Has (Form, Wide_Oid) and then Rec.Value >= Narrow_Limit then
               Field := F_Form;
               return;
            end if;
         when List =>
            if Rec.Extent > Max_List_Items then
               Field := F_Extent;
               return;
            end if;
            if Big (Rec.Value) + Big (Rec.Extent) > Item_Count then
               Field := F_Value;
               return;
            end if;
            if not Has (Form, Short_List) and then Rec.Extent = 0 then
               Field := F_Extent;
               return;
            end if;
         when Number =>
            if Page > Max_Number_Page then
               Field := F_Id;
               return;
            end if;
            if Rec.Extent > Max_Number_Width then
               Field := F_Extent;
               return;
            end if;
            if Has (Form, Flag_Set) then
               if Rec.Extent /= 0 or else Rec.Value /= Flag_Set_Value then
                  Field := F_Form;
                  return;
               end if;
            elsif Rec.Extent < Max_Number_Width and then Rec.Value >= Byte_Range (Rec.Extent) then
               Field := F_Value;
               return;
            end if;
         when Counted =>
            if Page > Max_Number_Page then
               Field := F_Id;
               return;
            end if;
            if Has (Form, Opcode) /= (Page = 0) then
               Field := F_Form;
               return;
            end if;
            if Big (Rec.Value) + Big (Rec.Extent) > Pool_Len then
               Field := F_Value;
               return;
            end if;
            if Has (Form, Long_Length) and then Needed_Width (Big (Rec.Extent)) = Word_Width then
               Field := F_Form;
               return;
            end if;
         when Reference =>
            if Rec.Extent /= 0 then
               Field := F_Extent;
               return;
            end if;
            if Has (Form, Wide_Oid) and then Rec.Value >= Narrow_Limit then
               Field := F_Form;
               return;
            end if;
         when Token =>
            if Rec.Extent /= 0 then
               Field := F_Extent;
               return;
            end if;
            if Rec.Value > U32 (U8'Last) or else not Is_Token_Lead (U8 (Rec.Value mod U8_Modulus))
              or else (U8 (Rec.Value mod U8_Modulus) and Page_Mask) /= Page
            then
               Field := F_Value;
               return;
            end if;
      end case;
      Bad := False;
   end Record_Form;

   function Item_Fits (Item : Item_Row; Short : Boolean; Encoding : Stream_Encoding) return Boolean is
     (if Item.Kind = Code (Number_Item) then Item.Value < U16_Modulus
      elsif Item.Kind = Code (Number_Fa_Item) then not Short and then Item.Value < U16_Modulus
      elsif Item.Kind = Code (Oid_Item) then
        not Short and then Encoding = C4_Encoding and then Item.Value < Narrow_Limit
      elsif Item.Kind = Code (Wide_Oid_Item) then not Short and then Encoding = C4_Encoding
      else False);

   function Long_List_Reads_Otherwise (Rec : Record_Row; Items : Item_Array) return Boolean is
     (Items'First = 0 and then (Items (Big (Rec.Value)).Kind = Code (Number_Fa_Item)
      or else (Rec.Extent = U32 (Object_Items) and then Items (Big (Rec.Value)).Kind = Code (Number_Item)
               and then Items (Big (Rec.Value) + 1).Kind in Code (Oid_Item) | Code (Wide_Oid_Item))))
   with
     Pre => Rec.Extent >= 1 and then Big (Rec.Value) + Big (Rec.Extent) <= Items'Length;

   No_Pair : constant Big := -1;

   function Leads_Pair (Rec : Record_Row) return Boolean is
     (Rec.Shape = Code (Token)
      or else (Rec.Shape = Code (Number) and then Rec.Extent = 0 and then not Has (Rec.Form, Flag_Set)));

   function Pair_Lead (Rec : Record_Row) return U8 is
     (if Rec.Shape = Code (Token) then U8 (Rec.Value mod U8_Modulus)
      else (U8 (Clear_Nibble) * Nibble_Modulus) or (Attribute_Low_First + Page_Of (Rec.Id)));

   function Close_Lead (Open : Record_Row) return U8 is (Close_First or Page_Of (Open.Id));

   function Reads_On (Lead : U8) return Boolean is
     (Lead /= Number_Fixed and then not (Lead >= Close_First and then Lead <= Close_Fixed_Last));

   function Misread (Pair : Big; Next_Id_Byte : U8; Encoding : Stream_Encoding) return Boolean is
     (Pair /= No_Pair and then Is_Listed (Next_Id_Byte, Encoding));

   function After_Close (Open : Record_Row; Row : Big) return Big is
     (if Reads_On (Close_Lead (Open)) then Row else No_Pair);

   function After_Record (Rec : Record_Row; Row : Big) return Big is
     (if Leads_Pair (Rec) and then Reads_On (Pair_Lead (Rec)) then Row else No_Pair);

   procedure Check_Run
     (Records : Record_Array; Items : Item_Array; Pool : Byte_Array; Running, Last : Big; Tail : Span;
      Encoding : Stream_Encoding; Stack : in out U32_Array; Refused : out Boolean; Why : out Refusal)
   with
     Pre => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then Stack'First = 0
       and then Running in 0 .. Last and then Last <= Records'Length
   is
      Depth   : Big;
      Rec     : Record_Row;
      Limit   : Big;
      Top     : Big;
      Bad     : Boolean;
      Field   : Record_Field;
      Pair    : Big;
   begin
      Refused := True;
      Why := No_Refusal;
      Depth := 0;
      Pair := No_Pair;
      for I in Running .. Last - 1 loop
         pragma Loop_Invariant (Depth in 0 .. Stack'Length);
         Rec := Records (I);
         while Depth > 0 loop
            pragma Loop_Invariant (Depth in 1 .. Stack'Length);
            pragma Loop_Variant (Decreases => Depth);
            Top := Big (Stack (Depth - 1));
            exit when Top < Records'Length and then Big (Records (Top).Scope_End) > I;
            Depth := Depth - 1;
            if Top < Records'Length and then not Has (Records (Top).Form, Unclosed) then
               if Misread (Pair, Id_Byte (Records (Top).Id), Encoding) then
                  Why := On_Record (F_Id, Pair, Rules.Record_Form);
                  return;
               end if;
               Pair := After_Close (Records (Top), Top);
            end if;
         end loop;
         if Misread (Pair, Id_Byte (Rec.Id), Encoding) then
            Why := On_Record (F_Id, Pair, Rules.Record_Form);
            return;
         end if;
         Pair := After_Record (Rec, I);
         Limit := Last;
         Top := (if Depth > 0 then Big (Stack (Depth - 1)) else Records'Length);
         if Top < Records'Length then
            Limit := Big (Records (Top).Scope_End);
         end if;
         if Opens (Rec.Shape) then
            if Big (Rec.Scope_End) <= I or else Big (Rec.Scope_End) > Limit then
               Why := On_Record (F_End, I, Record_Scope);
               return;
            end if;
            if Has (Rec.Form, Unclosed) then
               if Big (Rec.Scope_End) /= Last then
                  Why := On_Record (F_End, I, Record_Scope);
                  return;
               end if;
               if Top < Records'Length and then not Has (Records (Top).Form, Unclosed) then
                  Why := On_Record (F_Form, I, Record_Scope);
                  return;
               end if;
            end if;
            if Depth >= Stack'Length then
               Why := On_Record (F_End, I, Record_Scope);
               return;
            end if;
            Stack (Depth) := U32 (I);
            Depth := Depth + 1;
         elsif Big (Rec.Scope_End) /= I + 1 then
            Why := On_Record (F_End, I, Record_Scope);
            return;
         end if;
         Record_Form (Rec, Items'Length, Pool'Length, Encoding, Bad, Field);
         if Bad then
            Why := On_Record (Field, I, Rules.Record_Form);
            return;
         end if;
         if Rec.Shape = Code (List) then
            for It in Big (Rec.Value) .. Big (Rec.Value) + Big (Rec.Extent) - 1 loop
               if not Item_Fits (Items (It), Has (Rec.Form, Short_List), Encoding) then
                  Why := At_Field (T_Item, Item_Field'Pos (F_Kind), It, Item_Form);
                  return;
               end if;
            end loop;
            if not Has (Rec.Form, Short_List) and then Long_List_Reads_Otherwise (Rec, Items) then
               Why := On_Record (F_Extent, I, Rules.Record_Form);
               return;
            end if;
         end if;
      end loop;
      while Depth > 0 loop
         pragma Loop_Invariant (Depth in 1 .. Stack'Length);
         pragma Loop_Variant (Decreases => Depth);
         Top := Big (Stack (Depth - 1));
         Depth := Depth - 1;
         if Top < Records'Length and then not Has (Records (Top).Form, Unclosed) then
            if Misread (Pair, Id_Byte (Records (Top).Id), Encoding) then
               Why := On_Record (F_Id, Pair, Rules.Record_Form);
               return;
            end if;
            Pair := After_Close (Records (Top), Top);
         end if;
      end loop;
      if Big (Tail.Len) > List_Tag_At - Pair_Len and then Big (Tail.First) + Big (Tail.Len) <= Pool'Length
        and then Misread (Pair, Pool (Big (Tail.First) + List_Tag_At - Pair_Len), Encoding)
      then
         Why := On_Record (F_Id, Pair, Rules.Record_Form);
         return;
      end if;
      Refused := False;
   end Check_Run;


   function Values_Called_For (Records : Record_Array; First, Last : Big) return Big with
     Pre  => Records'First = 0 and then First in 0 .. Last and then Last <= Records'Length,
     Post => Values_Called_For'Result in 0 .. Four_Values * (Last - First)
   is
      N   : Big := 0;
      Rec : Record_Row;
   begin
      for I in First .. Last - 1 loop
         pragma Loop_Invariant (N in 0 .. Four_Values * (I - First));
         Rec := Records (I);
         if (Rec.Shape = Code (Object) or else Rec.Shape = Code (Reference)) and then Has (Rec.Form, Bare_Oid) then
            N := N + 1;
         elsif Rec.Shape = Code (Number) and then Rec.Extent = 0 and then not Has (Rec.Form, Flag_Set)
           and then Calls_For_Four (Rec.Id)
         then
            N := N + Four_Values;
         end if;
      end loop;
      return N;
   end Values_Called_For;

   procedure Check_Heaps
     (Heaps : Heap_Array; C_Heaps : C_Heap_Row_Array; Records : Record_Array; Items : Item_Array; Pool : Byte_Array;
      Stack : in out U32_Array; Refused : out Boolean; Why : out Refusal)
   with
     Pre => Heaps'First = 0 and then C_Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Pool'First = 0 and then Stack'First = 0
   is
      Running : Big := 0;
      Last    : Big;
   begin
      Refused := True;
      Why := No_Refusal;
      for H in Heaps'Range loop
         pragma Loop_Invariant (Running in 0 .. Records'Length);
         if Big (Heaps (H).Records_First) /= Running then
            Why := At_Field (T_Heap, Heap_Field'Pos (F_Records), H, Heap_Records);
            return;
         end if;
         Last := Running + Big (Heaps (H).Records_Count);
         if Last > Records'Length then
            Why := At_Field (T_Heap, Heap_Field'Pos (F_Records), H, Row_Range);
            return;
         end if;
         Check_Run (Records, Items, Pool, Running, Last, Heaps (H).Tail, C4_Encoding, Stack, Refused, Why);
         if Refused then
            return;
         end if;
         Refused := True;
         Running := Last;
      end loop;
      for H in C_Heaps'Range loop
         pragma Loop_Invariant (Running in 0 .. Records'Length);
         if Big (C_Heaps (H).Records_First) /= Running then
            Why := At_Field (T_C_Heap, C_Heap_Slot (F_Records), H, Heap_Records);
            return;
         end if;
         Last := Running + Big (C_Heaps (H).Records_Count);
         if Last > Records'Length then
            Why := At_Field (T_C_Heap, C_Heap_Slot (F_Records), H, Row_Range);
            return;
         end if;
         Check_Run (Records, Items, Pool, Running, Last, C_Heaps (H).Tail, C_Encoding, Stack, Refused, Why);
         if Refused then
            return;
         end if;
         Refused := True;
         if Big (C_Heaps (H).Values_Count) /= Values_Called_For (Records, Running, Last) then
            Why := At_Field (T_C_Heap, C_Heap_Slot (F_Values), H, C_Heap_Values);
            return;
         end if;
         Running := Last;
      end loop;
      if Running /= Records'Length then
         Why := At_Field (T_Heap, Heap_Field'Pos (F_Records), (if Heaps'Length > 0 then Heaps'Length - 1 else 0),
                          Heap_Records);
         return;
      end if;
      Refused := False;
   end Check_Heaps;

   procedure Check
     (File_Count, Inner_Count : Big; Sections : Section_Array; Opaques : Opaque_Array; Deviations : Deviation_Array;
      Heaps : Heap_Array; C_Heaps : C_Heap_Row_Array; Records : Record_Array; Items : Item_Array;
      Type_Count, Link_Lists : Big; Pool : Byte_Array; Order : in out U32_Array; Key : in out U64_Array;
      Tag_Dup, Data_Seen, Name_Seen, Heap_Owned, Opaque_Owned, Dev_Dup : in out Byte_Array; Stack : in out U32_Array;
      Refused : out Boolean; Why : out Refusal)
   is
   begin
      Refused := True;
      Why := At_Field (T_File, 0, 0, Rules.File_Row);
      if File_Count /= 1 then
         return;
      end if;
      if Sections'Length > Order'Length or else Sections'Length > Key'Length or else Sections'Length > Tag_Dup'Length
        or else Sections'Length > Data_Seen'Length or else Sections'Length > Name_Seen'Length
        or else Heaps'Length > Heap_Owned'Length or else Opaques'Length > Opaque_Owned'Length
        or else Deviations'Length > Order'Length or else Deviations'Length > Key'Length
        or else Deviations'Length > Dev_Dup'Length
      then
         Why := At_Field (T_File, 0, 0, Row_Range);
         return;
      end if;
      Check_Deviations
        (File_Count, Sections'Length, Heaps'Length, Type_Count, Link_Lists, Deviations, Order, Key, Dev_Dup, Refused,
         Why);
      if Refused then
         return;
      end if;
      Check_Sections
        (Inner_Count, Sections, Opaques, Heaps, Order, Key, Tag_Dup, Data_Seen, Name_Seen, Heap_Owned, Opaque_Owned,
         Refused, Why);
      if Refused then
         return;
      end if;
      Check_Heaps (Heaps, C_Heaps, Records, Items, Pool, Stack, Refused, Why);
   end Check;

end Lw.Validate;
