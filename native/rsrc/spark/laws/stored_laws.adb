with Node_Laws;
with Pane_Laws;
with Draw_Laws;
with Graph_Laws;
with Interfaces.C; use Interfaces.C;
with Interfaces.C.Strings;
with Lw;           use Lw;
with Lw.Rows;      use Lw.Rows;
with Lw.Types;     use Lw.Types;
with Lw.Maps;      use Lw.Maps;
with Lw.Heap_Format;
with Ada.Strings.Fixed;
with Lw.Table_Rows;
with System;
with Edit_Laws;
with Declared_Laws;
with Derived_Laws;
with Text_Laws;

package body Stored_Laws is

   package Sections is new Rows_Of (Section_Row, T_Section);
   package Deviations is new Rows_Of (Deviation_Row, T_Deviation);
   package Faults is new Rows_Of (Fault_Row, T_Fault);
   package Heaps is new Rows_Of (Heap_Row, T_Heap);
   package Records is new Rows_Of (Record_Row, T_Record);
   package Items is new Rows_Of (Item_Row, T_Item);
   package Pools is new Rows_Of (Type_Pool_Row, T_Type_Pool);
   package Type_Rows is new Rows_Of (Type_Row, T_Type);
   package Words is new Rows_Of (Word_Row, T_Word);
   package Maps_Of is new Rows_Of (Type_Map_Row, T_Type_Map);
   package Entries is new Rows_Of (Type_Map_Entry_Row, T_Type_Map_Entry);
   package Heap_Types is new Rows_Of (Heap_Types_Row, T_Heap_Types);

   Tag_Bdhb : constant U32 := Fourcc ("BDHb");
   Tag_Fphb : constant U32 := Fourcc ("FPHb");
   Enum_Limit : constant := 64;

   function Last (N : U32) return Row_Index'Base is (Row_Index'Base (N) - 1);

   function Shape_Is (T : Type_Row; S : Shape) return Boolean is (T.Shape = Code (S));

   procedure Parse_Statuses (C : in out Context; Result : Status) is
   begin
      Tally (C, U64 (Status'Pos (Result)));
   end Parse_Statuses;

   procedure Sections_By_Tag (C : in out Context) is
      N : U32;
      S : constant Sections.Row_Access := Sections.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         Tally (C, U64 (S (K).Tag));
      end loop;
   end Sections_By_Tag;

   procedure Compressed_By_Tag (C : in out Context) is
      N : U32;
      S : constant Sections.Row_Access := Sections.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         if S (K).Compressed /= 0 then
            Tally (C, U64 (S (K).Tag));
         end if;
      end loop;
   end Compressed_By_Tag;

   procedure Deviations_By_Rule (C : in out Context) is
      N : U32;
      D : constant Deviations.Row_Access := Deviations.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         Tally (C, U64 (D (K).Rule));
      end loop;
   end Deviations_By_Rule;

   procedure Section_Ids_Ascend (C : in out Context) is
      N : U32;
      S : constant Sections.Row_Access := Sections.Get (C, N);
   begin
      for K in 1 .. Last (N) loop
         if S (K).Tag = S (K - 1).Tag and then S (K).Id <= S (K - 1).Id then
            Fail (C, T_Section, U32 (K), "id " & Img (S (K).Id) & " follows id " & Img (S (K - 1).Id));
         end if;
      end loop;
   end Section_Ids_Ascend;

   procedure Heap_Sections_Are_Heaps (C : in out Context) is
      N : U32;
      S : constant Sections.Row_Access := Sections.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         if (S (K).Tag = Tag_Bdhb or else S (K).Tag = Tag_Fphb) and then S (K).Body_Table /= Code (T_Heap) then
            Fail (C, T_Section, U32 (K), "a heap section held in table " & Img (U64 (S (K).Body_Table)));
         end if;
      end loop;
   end Heap_Sections_Are_Heaps;

   procedure Faults_By_Reason (C : in out Context) is
      N : U32;
      F : constant Faults.Row_Access := Faults.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         Tally (C, U64 (F (K).Reason));
      end loop;
   end Faults_By_Reason;

   procedure Heaps_Framed_To_End (C : in out Context) is
      N : U32;
      H : constant Heaps.Row_Access := Heaps.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         if H (K).Tail.Len /= 0 then
            Fail (C, T_Heap, U32 (K), Img (U64 (H (K).Tail.Len)) & " bytes after the last framed record");
         end if;
      end loop;
   end Heaps_Framed_To_End;

   procedure Records_By_Shape (C : in out Context) is
      N : U32;
      R : constant Records.Row_Access := Records.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         Tally (C, U64 (R (K).Shape));
      end loop;
   end Records_By_Shape;

   procedure Record_Forms (C : in out Context) is
      N : U32;
      R : constant Records.Row_Access := Records.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         for Bit in Lw.Heap_Format.Form_Bit loop
            declare
               Mask : constant U8 := 2 ** Lw.Heap_Format.Form_Bit'Pos (Bit);
            begin
               if (R (K).Form and Mask) /= 0 then
                  Tally (C, U64 (Mask));
               end if;
            end;
         end loop;
      end loop;
   end Record_Forms;

   procedure Counted_Length_Widths (C : in out Context) is
      package F renames Lw.Heap_Format;
      use type F.Length_Width;
      Width_Shift : constant := 2 ** 16;
      N     : U32;
      R     : constant Records.Row_Access := Records.Get (C, N);
      Width : F.Length_Width;
   begin
      for K in 0 .. Last (N) loop
         if R (K).Shape = F.Code (F.Counted) then
            Width := F.Written_Width (Big (R (K).Extent), F.Has (R (K).Form, F.Long_Length));
            if Width /= F.Byte_Width then
               Tally (C, U64 (F.Length_Width'Pos (Width)) * Width_Shift + U64 (R (K).Id));
            end if;
         end if;
      end loop;
   end Counted_Length_Widths;

   procedure Items_By_Kind (C : in out Context) is
      N : U32;
      I : constant Items.Row_Access := Items.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         Tally (C, U64 (I (K).Kind));
      end loop;
   end Items_By_Kind;

   procedure Heap_Types_Decoded (C : in out Context) is
      N : U32;
      H : constant Heap_Types.Row_Access := Heap_Types.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         if H (K).Form = Code (Other_Types) then
            Fail (C, T_Heap_Types, U32 (K), Img (U64 (H (K).Rest.Len)) & " bytes in no known form");
         end if;
      end loop;
   end Heap_Types_Decoded;

   procedure Heap_Types_At_Tail (C : in out Context) is
      N, Np : U32;
      H     : constant Heap_Types.Row_Access := Heap_Types.Get (C, N);
      P     : constant Pools.Row_Access := Pools.Get (C, Np);
      Top   : U32 := 0;
      Found : Boolean := False;
   begin
      for K in 0 .. Last (Np) loop
         if P (K).Grammar = Code (Pool_Grammar) then
            Top := P (K).Top_Count;
            Found := True;
            exit;
         end if;
      end loop;
      if not Found then
         return;
      end if;
      for K in 0 .. Last (N) loop
         if H (K).Form = Code (Compact) and then Top /= 0 and then U64 (H (K).B) + U64 (H (K).A) - 1 /= U64 (Top) then
            Fail (C, T_Heap_Types, U32 (K), "the run of " & Img (U64 (H (K).A)) & " from position " & Img (U64 (H (K).B)) &
                    " ends short of the " & Img (U64 (Top)) & " top-level types");
         end if;
      end loop;
   end Heap_Types_At_Tail;

   procedure Type_Indices_In_Pool (C : in out Context) is
      Np, Nt, Nw : U32;
      P          : constant Pools.Row_Access := Pools.Get (C, Np);
      T          : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
      W          : constant Words.Row_Access := Words.Get (C, Nw);
   begin
      for Pi in 0 .. Last (Np) loop
         declare
            Size : constant U32 := P (Pi).Types_Count;
         begin
            for K in 0 .. Last (P (Pi).Top_Count) loop
               if W (Row_Index (P (Pi).Top_First) + K).Value >= Size then
                  Fail (C, T_Type_Pool, U32 (Pi), "top-level entry " & Img (U64 (K)) & " names type " &
                          Img (U64 (W (Row_Index (P (Pi).Top_First) + K).Value)) & " of " & Img (U64 (Size)));
               end if;
            end loop;
            for I in Row_Index (P (Pi).Types_First) .. Row_Index (P (Pi).Types_First) + Last (Size + P (Pi).Nested_Count) loop
               declare
                  Ty : constant Type_Row := T (I);
               begin
                  if Shape_Is (Ty, Array_Shape) or else Shape_Is (Ty, Pointer) or else Shape_Is (Ty, Holder)
                    or else Shape_Is (Ty, Block_Of)
                  then
                     if Ty.A >= Size then
                        Fail (C, T_Type, U32 (I), "names type " & Img (U64 (Ty.A)) & " of " & Img (U64 (Size)));
                     end if;
                  elsif Shape_Is (Ty, Cluster) or else Shape_Is (Ty, Func) or else Shape_Is (Ty, Refnum)
                    or else Shape_Is (Ty, Map_Shape)
                  then
                     for K in 0 .. Last (Ty.Words_Count) loop
                        if W (Row_Index (Ty.Words_First) + K).Value >= Size then
                           Fail (C, T_Type, U32 (I), "word " & Img (U64 (K)) & " names type " &
                                   Img (U64 (W (Row_Index (Ty.Words_First) + K).Value)) & " of " & Img (U64 (Size)));
                        end if;
                     end loop;
                  end if;
               end;
            end loop;
         end;
      end loop;
   end Type_Indices_In_Pool;

   function In_Run (Row, First, N : U32) return Boolean is (Row >= First and then Row - First < N);

   procedure Typedef_Bases_Nested (C : in out Context) is
      Np, Nt : U32;
      P      : constant Pools.Row_Access := Pools.Get (C, Np);
      T      : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
   begin
      for I in 0 .. Last (Nt) loop
         if Shape_Is (T (I), Typedef) then
            declare
               Found : Boolean := False;
            begin
               for Pi in 0 .. Last (Np) loop
                  if In_Run (U32 (I), P (Pi).Types_First, P (Pi).Types_Count + P (Pi).Nested_Count) then
                     Found := True;
                     if not In_Run (T (I).B, P (Pi).Types_First + P (Pi).Types_Count, P (Pi).Nested_Count) then
                        Fail (C, T_Type, U32 (I), "its base is row " & Img (U64 (T (I).B)) & ", not a nested row of its pool");
                     end if;
                     exit;
                  end if;
               end loop;
               if not Found then
                  Fail (C, T_Type, U32 (I), "a typedef in no pool");
               end if;
            end;
         end if;
      end loop;
   end Typedef_Bases_Nested;

   Held_Shift : constant := 2 ** 8;

   procedure Held_Type_Codes (C : in out Context) is
      Np, Nt : U32;
      P      : constant Pools.Row_Access := Pools.Get (C, Np);
      T      : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
   begin
      for Pi in 0 .. Last (Np) loop
         for I in Row_Index (P (Pi).Types_First) .. Row_Index (P (Pi).Types_First) + Last (P (Pi).Types_Count + P (Pi).Nested_Count) loop
            if (Shape_Is (T (I), Holder) or else Shape_Is (T (I), Block_Of)) and then T (I).A < P (Pi).Types_Count then
               Tally (C, U64 (T (I).Code) * Held_Shift + U64 (T (Row_Index (P (Pi).Types_First) + Row_Index (T (I).A)).Code));
            end if;
         end loop;
      end loop;
   end Held_Type_Codes;

   procedure Type_Index_Counts (C : in out Context) is
      N : U32;
      T : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         if Shape_Is (T (K), Map_Shape) then
            Tally (C, U64 (T (K).Code) * Held_Shift + U64 (T (K).Words_Count));
         elsif Shape_Is (T (K), Unit_Shape) then
            if T (K).Words_Count mod 2 /= 0 then
               Fail (C, T_Type, U32 (K), "a unit type of" & T (K).Words_Count'Image & " words");
            end if;
            Tally (C, U64 (T (K).Code) * Held_Shift + U64 (T (K).Words_Count / 2));
         end if;
      end loop;
   end Type_Index_Counts;

   Pattern_Shift : constant := 2 ** 16;

   procedure Function_Trailers (C : in out Context) is
      N : U32;
      T : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         if Shape_Is (T (K), Func) then
            if T (K).C = 0 then
               Fail (C, T_Type, U32 (K), "a trailer of" & T (K).Rest.Len'Image & " bytes not read");
            end if;
            Tally (C, U64 (T (K).C));
         end if;
      end loop;
   end Function_Trailers;

   procedure Function_Patterns (C : in out Context) is
      N : U32;
      T : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         if Shape_Is (T (K), Func) and then T (K).C /= 0 then
            Tally (C, U64 (T (K).B) * Pattern_Shift + U64 (T (K).Words_Count));
         end if;
      end loop;
   end Function_Patterns;

   type List_Length is (Empty_List, One_More_Than_Parameters, Other_Length);

   procedure Function_Trailer_Lists (C : in out Context) is
      N      : U32;
      T      : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
      Bytes  : U32;
      Length : List_Length;
   begin
      for K in 0 .. Last (N) loop
         if Shape_Is (T (K), Func) and then T (K).C /= 0 then
            Bytes := T (K).Extra_Count - T (K).Words_Count;
            Length := (if Bytes = 0 then Empty_List elsif Bytes = T (K).Words_Count + 1 then One_More_Than_Parameters
                       else Other_Length);
            Tally (C, U64 (List_Length'Pos (Length)));
         end if;
      end loop;
   end Function_Trailer_Lists;

   Refnum_Kind_Shift : constant := 2 ** 8;
   Value_Shift       : constant := 2 ** 32;
   Item_Ident_At     : constant := 2;

   type Tail_State is (No_Tail, Tail_Read, Tail_Left);

   procedure Refnum_Tails (C : in out Context) is
      N     : U32;
      T     : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
      State : Tail_State;
   begin
      for K in 0 .. Last (N) loop
         if Shape_Is (T (K), Refnum) then
            State := (if T (K).Extra_Count /= 0 then Tail_Read elsif T (K).Rest.Len = 0 then No_Tail else Tail_Left);
            Tally (C, U64 (T (K).A) * Refnum_Kind_Shift + U64 (Tail_State'Pos (State)));
         end if;
      end loop;
   end Refnum_Tails;

   function Tag_Refnum (Kind : U32) return Boolean is
     (Kind = Visa or else Kind = Ivi or else Kind = User_Defined or else Kind = User_Defined_Tag
      or else Kind = User_Defined_Tag_Flattened);

   procedure Refnum_Tail_Values (C : in out Context) is
      N, Nw : U32;
      T     : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
      W     : constant Words.Row_Access := Words.Get (C, Nw);
      First : Row_Index;
      Value : U64;
   begin
      for K in 0 .. Last (N) loop
         if Shape_Is (T (K), Refnum) and then T (K).Extra_Count /= 0 then
            First := Row_Index (T (K).Extra_First);
            Value := (if Tag_Refnum (T (K).A) then 0
                      elsif T (K).A /= Refnum_Value (Lv_Object_Control) then U64 (W (First).Value)
                      elsif T (K).Extra_Count > Item_Ident_At then U64 (W (First + Item_Ident_At).Value)
                      else 0);
            Tally (C, U64 (T (K).A) * Value_Shift + Value);
         end if;
      end loop;
   end Refnum_Tail_Values;

   package Text_Rows is new Rows_Of (Text_Row, T_Text);

   Assembly_Version : constant String := ", Version=";

   type Id_List is array (Positive range <>) of U32;

   function Ids_Are (W : Words.Row_Access; First : Row_Index; N : Row_Index'Base; Ids : Id_List) return Boolean is
     (N = Ids'Length
      and then (for all K in Ids'Range =>
                  W (First + 1 + Auto_Ref_Entry_Words * Row_Index'Base (K - 1)).Value = Ids (K)));

   procedure Dot_Net_Auto_Ref_Tails (C : in out Context) is
      N, Nw, Nx : U32;
      T         : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
      W         : constant Words.Row_Access := Words.Get (C, Nw);
      X         : constant Text_Rows.Row_Access := Text_Rows.Get (C, Nx);
      First     : Row_Index;
      Entries   : Row_Index'Base;
   begin
      for K in 0 .. Last (N) loop
         if Shape_Is (T (K), Refnum) and then (T (K).A = Dot_Net or else T (K).A = Auto_Ref) then
            First := Row_Index (T (K).Extra_First);
            if T (K).Rest.Len /= 0 or else T (K).Extra_Count = 0 or else W (First).Value /= 1 then
               Fail (C, T_Type, U32 (K), Img (U64 (T (K).Rest.Len)) & " bytes left," & Img (U64 (T (K).Extra_Count))
                     & " words read");
            elsif T (K).A = Dot_Net then
               if T (K).Extra_Count /= 1 or else T (K).Texts_Count /= 1
                 or else Ada.Strings.Fixed.Index (Text (C, X (Row_Index (T (K).Texts_First)).Content),
                                                  Assembly_Version) = 0
               then
                  Fail (C, T_Type, U32 (K), Img (U64 (T (K).Extra_Count)) & " words and" & Img (U64 (T (K).Texts_Count))
                        & " texts");
               end if;
               Tally (C, U64 (T (K).A) * Refnum_Kind_Shift + U64 (T (K).Texts_Count));
            else
               Entries := (Row_Index'Base (T (K).Extra_Count) - Auto_Ref_Bare_Words) / Auto_Ref_Entry_Words;
               if not Ids_Are (W, First, Entries, [1, 4]) and then not Ids_Are (W, First, Entries, [1, 2, 4]) then
                  Fail (C, T_Type, U32 (K), Img (U64 (Entries)) & " entries of other first words");
               end if;
               Tally (C, U64 (T (K).A) * Refnum_Kind_Shift + U64 (Entries));
            end if;
         end if;
      end loop;
   end Dot_Net_Auto_Ref_Tails;

   package Save_Rows is new Rows_Of (Lw.Table_Rows.Save_Record_Row, T_Save_Record);

   Code_Shift  : constant := 2 ** 16;
   Tag_Code    : constant := 16#37#;
   Refnum_Code : constant := 16#70#;

   procedure Tag_Versions (C : in out Context) is
      N, Nw, Ns : U32;
      T         : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
      W         : constant Words.Row_Access := Words.Get (C, Nw);
      Saves     : constant Save_Rows.Row_Access := Save_Rows.Get (C, Ns);
      Is_Refnum : Boolean;
      Texts     : U32;
      Version   : U32;
   begin
      for K in 0 .. Last (N) loop
         Is_Refnum := Shape_Is (T (K), Refnum) and then Tag_Refnum (T (K).A);
         if Is_Refnum or else Shape_Is (T (K), Tag) then
            Texts := (if not Is_Refnum then 0 elsif T (K).A = Visa then 1 else 2);
            if T (K).Extra_Count = 0 or else T (K).Texts_Count /= Texts or else Ns = 0 then
               Fail (C, T_Type, U32 (K), Img (U64 (T (K).Extra_Count)) & " words and" & Img (U64 (T (K).Texts_Count))
                     & " texts read");
            else
               Version := W (Row_Index (T (K).Extra_First + T (K).Extra_Count - 1)).Value;
               if Version /= Saves (0).Version then
                  Fail (C, T_Type, U32 (K), "version " & Hex (U64 (Version)) & ", the save record's "
                        & Hex (U64 (Saves (0).Version)));
               end if;
               if Is_Refnum then
                  Tally (C, Refnum_Code * Code_Shift + U64 (T (K).A) * Refnum_Kind_Shift + U64 (T (K).Extra_Count - 1));
               else
                  Tally (C, Tag_Code * Code_Shift);
               end if;
            end if;
         end if;
      end loop;
   end Tag_Versions;

   procedure Type_Shapes (C : in out Context) is
      N : U32;
      T : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         Tally (C, U64 (T (K).Shape));
      end loop;
   end Type_Shapes;

   procedure Labelled_Types (C : in out Context) is
      N : U32;
      T : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         if T (K).Has_Label /= 0 then
            Tally (C, U64 (T (K).Shape));
         end if;
      end loop;
   end Labelled_Types;

   procedure Enum_Types_Have_Items (C : in out Context) is
      N : U32;
      T : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         if Shape_Is (T (K), Enumeration) and then T (K).Texts_Count = 0 then
            Fail (C, T_Type, U32 (K), "an enum type with no items");
         end if;
      end loop;
   end Enum_Types_Have_Items;

   procedure Empty_Compound_Types (C : in out Context) is
      N : U32;
      T : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
   begin
      for K in 0 .. Last (N) loop
         declare
            X : constant Type_Row := T (K);
         begin
            if ((Shape_Is (X, Cluster) or else Shape_Is (X, Func) or else Shape_Is (X, Array_Shape)) and then X.Words_Count = 0)
              or else (Shape_Is (X, Enumeration) and then X.Texts_Count = 0)
            then
               Tally (C, U64 (X.Shape));
            end if;
         end;
      end loop;
   end Empty_Compound_Types;

   procedure Type_Map_Positions (C : in out Context) is
      Nm, Ne, Np : U32;
      M          : constant Maps_Of.Row_Access := Maps_Of.Get (C, Nm);
      E          : constant Entries.Row_Access := Entries.Get (C, Ne);
      P          : constant Pools.Row_Access := Pools.Get (C, Np);
   begin
      for I in 0 .. Last (Nm) loop
         if M (I).Pool = None then
            Fail (C, T_Type_Map, U32 (I), "names no pool");
         else
            declare
               Pool : constant Type_Pool_Row := P (Row_Index (M (I).Pool));
            begin
               for K in 0 .. Last (M (I).Entries_Count) loop
                  declare
                     At_Row : constant U32 := M (I).Entries_First + U32 (K);
                     X      : constant Type_Map_Entry_Row := E (Row_Index (At_Row));
                  begin
                     if M (I).Form = Code (Indexed) then
                        if X.Type_Index /= M (I).First + U32 (K) then
                           Fail (C, T_Type_Map_Entry, At_Row, "position " & Img (U64 (X.Type_Index)) & " where " &
                                   Img (U64 (M (I).First) + U64 (K)) & " follows");
                        end if;
                        if X.Type_Index = 0 or else X.Type_Index > Pool.Top_Count then
                           Fail (C, T_Type_Map_Entry, At_Row, "position " & Img (U64 (X.Type_Index)) & " of " &
                                   Img (U64 (Pool.Top_Count)) & " top-level types");
                        end if;
                     elsif X.Type_Index >= Pool.Types_Count then
                        Fail (C, T_Type_Map_Entry, At_Row, "type " & Img (U64 (X.Type_Index)) & " of " & Img (U64 (Pool.Types_Count)));
                     end if;
                  end;
               end loop;
            end;
         end if;
      end loop;
   end Type_Map_Positions;

   procedure Rows_By_Table (C : in out Context) is
   begin
      for T in Table_Id loop
         if Layer_Of (T) /= Catalogue and then T /= T_Extent then
            Tally (C, U64 (Header_Code (T)), U64 (Count_Of (C.Document, T)));
         end if;
      end loop;
   end Rows_By_Table;

   procedure Catalogue_Rows (C : in out Context) is
   begin
      for T in Table_Id loop
         if Layer_Of (T) = Catalogue then
            Tally (C, U64 (Header_Code (T)), U64 (Count_Of (No_Doc, T)));
         end if;
      end loop;
   end Catalogue_Rows;

   Rows_Field : constant := 16;

   Enum_Values_Table : constant Table_Id := T_Enum_Value;

   type Enum_Row is record
      Type_Name : Span;
      Name      : Span;
      Doc_Text  : Span;
      Value     : unsigned;
      Is_Flag   : unsigned;
   end record with
     Convention => C;

   package Enum_Rows is new Rows_Of (Enum_Row, Enum_Values_Table);

   procedure Allowed (Values : String; Mask : out U64; Usable : out Boolean) is
      N : U32;
      E : constant Enum_Rows.Row_Access := Enum_Rows.Get ((others => <>), N);
   begin
      Mask := 0;
      Usable := True;
      for K in 0 .. Last (N) loop
         if Catalogue_Text (E (K).Type_Name) = Values then
            if E (K).Is_Flag /= 0 or else E (K).Value >= Enum_Limit then
               Usable := False;
            else
               Mask := Mask or 2 ** Natural (E (K).Value);
            end if;
         end if;
      end loop;
   end Allowed;

   Max_Fields : constant := 64;

   type Field_Masks is array (Table_Id, 0 .. Max_Fields - 1) of U64;

   type Field_Flags is array (Table_Id, 0 .. Max_Fields - 1) of Boolean;

   Masks     : Field_Masks := [others => [others => 0]];
   Checked   : Field_Flags := [others => [others => False]];
   Masks_Set : Boolean := False;

   procedure Set_Masks is
      use Interfaces.C.Strings;
   begin
      for T in Table_Id loop
         declare
            Info : constant Info_Access := Describe (T);
         begin
            for F in 0 .. Natural (Info.Field_Count) - 1 loop
               if Layer_Of (T) /= Catalogue and then Info.Fields (F).Values /= Null_Ptr then
                  Allowed (Value (Info.Fields (F).Values), Masks (T, F), Checked (T, F));
               end if;
            end loop;
         end;
      end loop;
      Masks_Set := True;
   end Set_Masks;

   procedure Enum_Fields_Named (C : in out Context; Of_Layer : Layer) is
      use Interfaces.C.Strings;
   begin
      if not Masks_Set then
         Set_Masks;
      end if;
      for T in Table_Id loop
         if Layer_Of (T) = Of_Layer then
            declare
               Info : constant Info_Access := Describe (T);
               N    : U32 := 0;
               Raw  : Byte_View_Access := null;
            begin
               for F in 0 .. Natural (Info.Field_Count) - 1 loop
                  if Checked (T, F) then
                     if Raw = null then
                        Raw := Raw_Rows (C.Document, T, N);
                     end if;
                     for K in 1 .. U64 (N) loop
                        declare
                           Fi : constant Field_Info := Info.Fields (F);
                           V  : constant U64 := Field_Value (Raw, (K - 1) * U64 (Info.Row_Size) + U64 (Fi.Offset), Natural (Fi.Size));
                        begin
                           if V >= Enum_Limit or else (Masks (T, F) and 2 ** Natural (V)) = 0 then
                              Fail (C, T, U32 (K - 1), Value (Fi.Name) & " is " & Img (V) & ", no value of " & Value (Fi.Values));
                           end if;
                        end;
                     end loop;
                  end if;
               end loop;
            end;
         end if;
      end loop;
   end Enum_Fields_Named;

   procedure Stored_Enum_Fields_Named (C : in out Context) is
   begin
      Enum_Fields_Named (C, Stored);
   end Stored_Enum_Fields_Named;

   procedure Derived_Enum_Fields_Named (C : in out Context) is
   begin
      Enum_Fields_Named (C, Derived);
   end Derived_Enum_Fields_Named;

   Word_Bytes : constant := 4;

   Span_Field : constant := 12;
   Text_Field : constant := 14;

   function Pool_Length return Interfaces.C.size_t is
      function Pool (D : Doc; Len : access Interfaces.C.size_t) return System.Address with
        Import, Convention => C, External_Name => "lw_pool";
      Len  : aliased Interfaces.C.size_t := 0;
      Bits : constant System.Address := Pool (No_Doc, Len'Access);
      pragma Unreferenced (Bits);
   begin
      return Len;
   end Pool_Length;

   procedure Catalogue_Spans_In_Pool (C : in out Context) is
      use Interfaces.C.Strings;
      Limit : constant U64 := U64 (Pool_Length);
   begin
      for T in Table_Id loop
         if Layer_Of (T) = Catalogue then
            declare
               Info : constant Info_Access := Describe (T);
               N    : U32;
               Raw  : constant Byte_View_Access := Raw_Rows (No_Doc, T, N);
            begin
               for F in 0 .. Natural (Info.Field_Count) - 1 loop
                  declare
                     Fi : constant Field_Info := Info.Fields (F);
                  begin
                     if Natural (Fi.Kind) = Span_Field or else Natural (Fi.Kind) = Text_Field then
                        for K in 1 .. U64 (N) loop
                           declare
                              Base  : constant U64 := (K - 1) * U64 (Info.Row_Size) + U64 (Fi.Offset);
                              First : constant U64 := Field_Value (Raw, Base, Word_Bytes);
                              Len   : constant U64 := Field_Value (Raw, Base + Word_Bytes, Word_Bytes);
                           begin
                              if First + Len > Limit then
                                 Fail (C, T, U32 (K - 1), Value (Fi.Name) & " " & Img (First) & "+" & Img (Len) &
                                         " lies outside the catalogue pool of " & Img (Limit) & " bytes");
                              end if;
                           end;
                        end loop;
                     end if;
                  end;
               end loop;
            end;
         end if;
      end loop;
   end Catalogue_Spans_In_Pool;

   procedure Runs_Ascend (C : in out Context; Of_Layer : Layer) is
      use Interfaces.C.Strings;
   begin
      for T in Table_Id loop
         if Layer_Of (T) = Of_Layer then
            declare
               Info : constant Info_Access := Describe (T);
               N    : U32;
               Raw  : Byte_View_Access;
            begin
               for F in 0 .. Natural (Info.Field_Count) - 1 loop
                  declare
                     Fi  : constant Field_Info := Info.Fields (F);
                     Til : U64 := 0;
                  begin
                     if Natural (Fi.Kind) = Rows_Field then
                        Raw := Raw_Rows (C.Document, T, N);
                        for K in 1 .. U64 (N) loop
                           declare
                              Base  : constant U64 := (K - 1) * U64 (Info.Row_Size) + U64 (Fi.Offset);
                              First : constant U64 := Field_Value (Raw, Base, Word_Bytes);
                              Count : constant U64 := Field_Value (Raw, Base + Word_Bytes, Word_Bytes);
                           begin
                              if Count /= 0 then
                                 if First < Til then
                                    Fail (C, T, U32 (K - 1), Value (Fi.Name) & " starts at " & Img (First) &
                                            ", inside the run before it, which ends at " & Img (Til));
                                 end if;
                                 Til := First + Count;
                              end if;
                           end;
                        end loop;
                     end if;
                  end;
               end loop;
            end;
         end if;
      end loop;
   end Runs_Ascend;

   procedure Stored_Runs_Ascend (C : in out Context) is
   begin
      Runs_Ascend (C, Stored);
   end Stored_Runs_Ascend;

   procedure Derived_Runs_Ascend (C : in out Context) is
   begin
      Runs_Ascend (C, Derived);
   end Derived_Runs_Ascend;

   function Tables (List : Table_List) return Table_List_Ref is (new Table_List'(List));

   Registry : constant Law_List_Ref := new Law_List'
     ((Name => S ("parse_statuses"), Statement => S ("how many files lw_parse accepts and refuses, by status, equals the pinned table"),
       Needs => Tables ([T_File]), On_File => Parse_Statuses'Access, Key => Enum_Key, Key_Enum => S ("lw_status"),
       Pins => S ("ok=9251;not_rsrc=2201;no_file_inside=358"), others => <>),
      (Name => S ("sections_by_tag"), Statement => S ("the number of sections of each tag equals the pinned table"),
       Needs => Tables ([T_Section]), Check => Sections_By_Tag'Access, Key => Fourcc_Key, Pins => S (Pins_Sections_By_Tag), others => <>),
      (Name => S ("compressed_by_tag"), Statement => S ("the number of compressed sections of each tag equals the pinned table"),
       Needs => Tables ([T_Section]), Check => Compressed_By_Tag'Access, Key => Fourcc_Key, Pins => S (Pins_Compressed_By_Tag), others => <>),
      (Name => S ("deviations_by_rule"), Statement => S ("the number of deviations from each rule equals the pinned table"),
       Needs => Tables ([T_Section]), Check => Deviations_By_Rule'Access, Key => Enum_Key, Key_Enum => S ("lw_rule"),
       Pins => S (Pins_Deviations_By_Rule), others => <>),
      (Name => S ("section_ids_ascend"), Statement => S ("the sections of one tag are listed with their ids ascending"),
       Needs => Tables ([T_Section]), Check => Section_Ids_Ascend'Access, others => <>),
      (Name => S ("heap_sections_are_heaps"), Statement => S ("every BDHb and FPHb section is read as a heap"),
       Needs => Tables ([T_Section]), Check => Heap_Sections_Are_Heaps'Access, others => <>),
      (Name => S ("faults_by_reason"), Statement => S ("the number of faults of each reason equals the pinned table"),
       Needs => Tables ([T_Section]), Check => Faults_By_Reason'Access, Key => Enum_Key, Key_Enum => S ("lw_fault_reason"),
       Pins => S (Pins_Faults_By_Reason), others => <>),
      (Name => S ("heaps_framed_to_end"), Statement => S ("every heap is framed into records to its last byte"),
       Needs => Tables ([T_Heap]), Check => Heaps_Framed_To_End'Access, others => <>),
      (Name => S ("records_by_shape"), Statement => S ("the number of heap records of each shape equals the pinned table"),
       Needs => Tables ([T_Record]), Check => Records_By_Shape'Access, Key => Enum_Key, Key_Enum => S ("lw_record_shape"),
       Pins => S (Pins_Records_By_Shape), others => <>),
      (Name => S ("record_forms"), Statement => S ("the number of heap records carrying each form bit equals the pinned table"),
       Needs => Tables ([T_Record]), Check => Record_Forms'Access, Key => Enum_Key, Key_Enum => S ("lw_record_form"),
       Pins => S (Pins_Record_Forms), others => <>),
      (Name => S ("counted_length_widths"),
       Statement => S ("the number of bytes records whose length follows a marker in two or four bytes, by width and id, equals the pinned table"),
       Needs => Tables ([T_Record]), Check => Counted_Length_Widths'Access, Key => Hex_Key,
       Pins => S (Pins_Counted_Length_Widths), others => <>),
      (Name => S ("items_by_kind"), Statement => S ("the number of list items of each kind equals the pinned table"),
       Needs => Tables ([T_Item]), Check => Items_By_Kind'Access, Key => Enum_Key, Key_Enum => S ("lw_item_kind"),
       Pins => S (Pins_Items_By_Kind), others => <>),
      (Name => S ("heap_types_decoded"), Statement => S ("every DTHP section is in a known form"),
       Needs => Tables ([T_Heap_Types]), Check => Heap_Types_Decoded'Access, Expect_Documents => 1, Expect_Violations => 1,
       Reason => S ("the DTHP of a LabVIEW 7.0 save is in a form not yet decoded"), others => <>),
      (Name => S ("heap_types_at_tail"), Statement => S ("the compact run of heap types ends at the last top-level type of the file's pool"),
       Needs => Tables ([T_Heap_Types, T_Type_Pool]), Check => Heap_Types_At_Tail'Access, Expect_Documents => 13, Expect_Violations => 13,
       Reason => S ("12 GoCommando VIs and VI-File-Explorer.vi keep the heap type run away from the end of the top-level list; why is not yet decoded"),
       others => <>),
      (Name => S ("type_indices_in_pool"), Statement => S ("every type index a pool's types and top-level list hold names a type of that pool"),
       Needs => Tables ([T_Type_Pool, T_Type, T_Word]), Check => Type_Indices_In_Pool'Access, others => <>),
      (Name => S ("typedef_bases_nested"), Statement => S ("the base of every typedef is a nested row of its own pool"),
       Needs => Tables ([T_Type_Pool, T_Type]), Check => Typedef_Bases_Nested'Access, others => <>),
      (Name => S ("type_shapes"), Statement => S ("the number of types of each shape equals the pinned table"),
       Needs => Tables ([T_Type]), Check => Type_Shapes'Access, Key => Enum_Key, Key_Enum => S ("lw_type_shape"),
       Pins => S (Pins_Type_Shapes), others => <>),
      (Name => S ("labelled_types"), Statement => S ("the number of labelled types of each shape equals the pinned table"),
       Needs => Tables ([T_Type]), Check => Labelled_Types'Access, Key => Enum_Key, Key_Enum => S ("lw_type_shape"),
       Pins => S (Pins_Labelled_Types), others => <>),
      (Name => S ("held_type_codes"),
       Statement => S ("the types of shape LW_TYPE_HOLDER or LW_TYPE_BLOCK_OF whose index names a type of their pool, by their code and the code of that type, equal the pinned table"),
       Needs => Tables ([T_Type_Pool, T_Type]), Check => Held_Type_Codes'Access, Key => Hex_Key,
       Pins => S (Pins_Held_Type_Codes), others => <>),
      (Name => S ("function_trailers"),
       Statement => S ("the trailer of every function type is read: a flag half-word, a half-word, a flag word of 4 or 2 bytes per parameter and a counted list of bytes, to the end of its body; the functions by the bytes of their flag words equal the pinned table"),
       Needs => Tables ([T_Type]), Check => Function_Trailers'Access, Pins => S ("2=974;4=47844"), others => <>),
      (Name => S ("function_patterns"),
       Statement => S ("the functions by the half-word after their trailer's flag half-word and their number of parameters, that half-word in the upper 16 bits, equal the pinned table"),
       Needs => Tables ([T_Type]), Check => Function_Patterns'Access, Key => Hex_Key,
       Pins => S (Pins_Function_Patterns), others => <>),
      (Name => S ("function_trailer_lists"),
       Statement => S ("the functions by the length of the byte list that ends their trailer, against their number of parameters, equal the pinned table"),
       Needs => Tables ([T_Type]), Check => Function_Trailer_Lists'Access, Key => Named_Key,
       Key_Enum => S ("empty,one_more_than_parameters,other"),
       Pins => S ("empty=40902;one_more_than_parameters=7870;other=46"), others => <>),
      (Name => S ("refnum_tails"),
       Statement => S ("the refnums by kind, in the upper bits, and by whether nothing follows their client list or class name (0), what follows is read (1) or it is left undecoded (2), equal the pinned table"),
       Needs => Tables ([T_Type]), Check => Refnum_Tails'Access, Key => Hex_Key, Pins => S (Pins_Refnum_Tails),
       others => <>),
      (Name => S ("refnum_tail_values"),
       Statement => S ("the refnums whose tail is read, by kind, in the upper 32 bits, and by the first word read for a class instance, data value reference, event registration, dot_net or auto_ref refnum, or for a control the four characters that name its item, 0 for none and for a tag refnum, equal the pinned table"),
       Needs => Tables ([T_Type, T_Word]), Check => Refnum_Tail_Values'Access, Key => Hex_Key,
       Pins => S ("0x700000001=140;0x800000000=22160;0x84c565843=19;0xe00000000=241;0xf00000000=200"
                  & ";0x1400000000=67;0x1500000000=443;0x1700000000=1141;0x1800000001=175;0x1d00000000=212"
                  & ";0x1e00000000=10174;0x2000000000=2697;0x2000000001=1"),
       others => <>),
      (Name => S ("tag_versions"),
       Statement => S ("every refnum of kind visa, ivi, user_defined, user_defined_tag or user_defined_tag_flattened is read to its name, a count and that many half-words, but for visa a library name, and a word, and every type of the tag shape to a word after its kind; that word equals the version of the save record of its document; the refnums by code, kind and number of half-words, and the tag types by code, equal the pinned table"),
       Needs => Tables ([T_Type, T_Word, T_Save_Record]), Check => Tag_Versions'Access, Key => Hex_Key,
       Pins => S ("0x370000=616;0x700e00=107;0x700e01=134;0x700f00=108;0x700f01=92;0x701400=67;0x701500=129"
                  & ";0x701501=314;0x701d00=55;0x701d01=157"),
       others => <>),
      (Name => S ("dot_net_auto_ref_tails"),
       Statement => S ("every refnum of kind dot_net is read to its end as the word 1 and one counted text that holds ', Version='; every refnum of kind auto_ref is read to its end as the lead byte 1, a count and that many entries of five words, the first words of the entries 1 and 4, or 1, 2 and 4, and two words more; those refnums by kind, in the upper bits, and by their number of texts or entries equal the pinned table"),
       Needs => Tables ([T_Type, T_Word, T_Text]), Check => Dot_Net_Auto_Ref_Tails'Access, Key => Hex_Key,
       Pins => S ("0x702=81;0x703=59;0x1801=175"), others => <>),
      (Name => S ("type_index_counts"),
       Statement => S ("every unit type holds two words per unit; the maps by code and number of type indices, and the unit types by code and number of units, equal the pinned table"),
       Needs => Tables ([T_Type]), Check => Type_Index_Counts'Access, Key => Hex_Key,
       Pins => S (Pins_Type_Index_Counts), others => <>),
      (Name => S ("enum_types_have_items"), Statement => S ("every enum type has items"),
       Needs => Tables ([T_Type]), Check => Enum_Types_Have_Items'Access, others => <>),
      (Name => S ("empty_compound_types"),
       Statement => S ("the number of clusters and functions without members, enums without items and arrays without dimensions, by shape, equals the pinned table"),
       Needs => Tables ([T_Type]), Check => Empty_Compound_Types'Access, Key => Enum_Key, Key_Enum => S ("lw_type_shape"),
       Pins => S (Pins_Empty_Compound_Types), others => <>),
      (Name => S ("type_map_positions"), Statement => S ("every type map entry names a top-level position of its pool, consecutive from the map's first"),
       Needs => Tables ([T_Type_Map, T_Type_Map_Entry, T_Type_Pool]), Check => Type_Map_Positions'Access, others => <>),
      (Name => S ("stored_enum_fields_named"), Statement => S ("every stored field that holds an enumeration holds one of its values"),
       Needs => Tables ([T_Section]), Check => Stored_Enum_Fields_Named'Access, others => <>),
      (Name => S ("rows_by_table"), Statement => S ("the number of rows of each stored and derived table but the extents equals the pinned table"),
       Needs => Tables ([T_Section]), Check => Rows_By_Table'Access, Key => Table_Key, Pins => S (Pins_Rows_By_Table), others => <>),
      (Name => S ("catalogue_rows"), Statement => S ("the number of rows of each catalogue table equals the pinned table"),
       Needs => Tables ([T_Enum_Value]), Finish => Catalogue_Rows'Access, Key => Table_Key, Pins => S (Pins_Catalogue_Rows), others => <>),
      (Name => S ("catalogue_spans_in_pool"), Statement => S ("every text of a catalogue row lies in the catalogue pool"),
       Needs => Tables ([T_Enum_Value]), Finish => Catalogue_Spans_In_Pool'Access, others => <>),
      (Name => S ("stored_runs_ascend"), Statement => S ("the runs one field of a stored table owns ascend and do not overlap"),
       Needs => Tables ([T_Section]), Check => Stored_Runs_Ascend'Access, others => <>),
      (Name => S ("derived_runs_ascend"), Statement => S ("the runs one field of a derived table owns ascend and do not overlap"),
       Needs => Tables ([T_Object, T_Node]), Check => Derived_Runs_Ascend'Access, others => <>),
      (Name => S ("derived_enum_fields_named"),
       Statement => S ("every derived field that holds an enumeration holds one of its values"),
       Needs => Tables ([T_Object, T_Node]), Check => Derived_Enum_Fields_Named'Access, others => <>),
      (Name => S ("edit_identity_keeps_bytes"),
       Statement => S ("replacing every stored table that has rows with its own rows, all at once, commits and the result emits the document's bytes; so does replacing each such table alone, in the documents of every 16th file of the run in path order"),
       Needs => Tables ([T_Section]), Check => Edit_Laws.Identity_Edits'Access, others => <>),
      (Name => S ("edit_opaque_resized"),
       Statement => S ("in the documents of every 8th file of the run in path order, replacing the body of the first opaque section of a document with one a byte longer (a zero appended) or shorter (its last byte dropped) commits; the emission holds the new body in that section and every other section's body unchanged, and parses to a document that emits it again"),
       Needs => Tables ([T_Section, T_Opaque]), Check => Edit_Laws.Resized_Opaque'Access, others => <>),
      (Name => S ("save_stage_named"), Statement => S ("the version of every save record has a named release stage"),
       Needs => Tables ([T_Save_Record]), Check => Declared_Laws.Save_Stage_Named'Access, others => <>),
      (Name => S ("version_stages"), Statement => S ("the number of version records of each stage byte equals the pinned table"),
       Needs => Tables ([T_Version]), Check => Declared_Laws.Version_Stages'Access, Key => Hex_Key,
       Pins => S (Declared_Laws.Pins_Version_Stages), others => <>),
      (Name => S ("libn_clean"), Statement => S ("no library name in a LIBN section holds a control character"),
       Needs => Tables ([T_Section, T_Text_Block, T_Text]), Check => Declared_Laws.Libn_Clean'Access, others => <>),
      (Name => S ("vins_directory"),
       Statement => S ("the first VINS section lists, in order, the names of the LVIN files the others hold"),
       Needs => Tables ([T_Section, T_Text_Block, T_Text]), Check => Declared_Laws.Vins_Directory'Access, others => <>),
      (Name => S ("link_lists_walked"), Statement => S ("every link list is walked to its end"),
       Needs => Tables ([T_Link_List]), Check => Declared_Laws.Link_Lists_Walked'Access, others => <>),
      (Name => S ("bfal_records_framed"),
       Statement => S ("every BFAL section is a count and that many records of two words and a byte, to its end, and the first word of each record is no less than the one before"),
       Needs => Tables ([T_Section, T_Number_Block, T_Number_Record]), Check => Declared_Laws.Bfal_Records_Framed'Access,
       others => <>),
      (Name => S ("hbuf_texts"),
       Statement => S ("every HBUF section is a list of texts, each a u32 length and the text, to its end"),
       Needs => Tables ([T_Section, T_Text_Block]), Check => Declared_Laws.Hbuf_Texts'Access, others => <>),
      (Name => S ("fpts_tag_stores"),
       Statement => S ("every FPTS section is a diagram tag store, an oid and a tag count per object and their tags, read to its end"),
       Needs => Tables ([T_Section, T_Tag_Store]), Check => Declared_Laws.Fpts_Tag_Stores'Access, others => <>),
      (Name => S ("code_forms"), Statement => S ("the number of code sections of each form equals the pinned table"),
       Needs => Tables ([T_Code]), Check => Declared_Laws.Code_Forms'Access, Key => Enum_Key,
       Key_Enum => S ("lw_code_form"), Pins => S (Declared_Laws.Pins_Code_Forms), others => <>),
      (Name => S ("code_image_words"),
       Statement => S ("the number of code sections left in the image form, by the word at offset 16, equals the pinned table"),
       Needs => Tables ([T_Code]), Check => Declared_Laws.Code_Image_Words'Access, Key => Hex_Key,
       Pins => S (Declared_Laws.Pins_Code_Image_Words), others => <>),
      (Name => S ("code_regions_framed"),
       Statement => S ("in every code section of the regions form, the word at offset 0 lies in the regions, every fixup lies in the region it names, every fixup listed after a region's offset has an addend that, added to that offset, does not pass the fixup table, and every trailer text is printable ASCII"),
       Needs => Tables ([T_Code, T_Code_Region, T_Code_Import, T_Code_Fixup, T_Text]),
       Check => Declared_Laws.Code_Regions_Framed'Access, others => <>),
      (Name => S ("code_fixups_in_their_region"),
       Statement => S ("every fixup listed after a region's offset has an addend no more than that region's length"),
       Needs => Tables ([T_Code, T_Code_Region, T_Code_Fixup]), Check => Declared_Laws.Code_Fixups_In_Their_Region'Access,
       Expect_Documents => 1, Expect_Violations => 1,
       Reason => S ("one mx64 section of 78188602_kYili.png lists after a region of 1024 bytes a fixup whose addend, 1030, reaches 6 bytes into the next region"),
       others => <>),
      (Name => S ("code_call_fixups"),
       Statement => S ("in every i386 code section of the regions form, every fixup of kind 2 follows a byte 0xE8"),
       Needs => Tables ([T_Code, T_Code_Region, T_Code_Import, T_Code_Fixup]),
       Check => Declared_Laws.Code_Call_Fixups'Access, others => <>),
      (Name => S ("code_fixup_kinds"), Statement => S ("the number of code fixups of each kind equals the pinned table"),
       Needs => Tables ([T_Code_Fixup]), Check => Declared_Laws.Code_Fixup_Kinds'Access, Key => Hex_Key,
       Pins => S (Declared_Laws.Pins_Code_Fixup_Kinds), others => <>),
      (Name => S ("code_lists_framed"),
       Statement => S ("in every code section of the lists form, the word at offset 0 lies in the region; every entry but the last has an offset word that, with the word after it, lies in the region, and the last has offset word 1; and every page offset is the place in the region of an address word whose value lies in the region"),
       Needs => Tables ([T_Code, T_Code_Region]), Check => Declared_Laws.Code_Lists_Framed'Access, others => <>),
      (Name => S ("code_list_heads"),
       Statement => S ("the number of code sections of the lists form, by the word at offset 12, equals the pinned table"),
       Needs => Tables ([T_Code]), Check => Declared_Laws.Code_List_Heads'Access, Key => Hex_Key,
       Pins => S (Declared_Laws.Pins_Code_List_Heads), others => <>),
      (Name => S ("code_list_closings"),
       Statement => S ("the number of code sections of the lists form, by the word after the offset word 1 that closes the entries, equals the pinned table"),
       Needs => Tables ([T_Code]), Check => Declared_Laws.Code_List_Closings'Access, Key => Hex_Key,
       Pins => S (Declared_Laws.Pins_Code_List_Closings), others => <>),
      (Name => S ("code_list_trailers"),
       Statement => S ("the number of code sections of the lists form, by trailer_fill times two plus counted, equals the pinned table"),
       Needs => Tables ([T_Code]), Check => Declared_Laws.Code_List_Trailers'Access, Key => Hex_Key,
       Pins => S (Declared_Laws.Pins_Code_List_Trailers), others => <>),
      (Name => S ("gcdi_scopes_nest"),
       Statement => S ("every GCDI section is a count and that many records, each a lead byte of 1, 2 or 3 and, unless the lead is 3, a word, to its end; the records led by 2 and 3 nest as opening and closing brackets"),
       Needs => Tables ([T_Section, T_Number_Block, T_Number_Record]), Check => Declared_Laws.Gcdi_Scopes_Nest'Access,
       others => <>),
      (Name => S ("first_digests_of_nothing"),
       Statement => S ("the number of digest sections and save records of each tag whose first digest is the MD5 digest of no bytes equals the pinned table"),
       Needs => Tables ([T_Section, T_Digest, T_Save_Record]), Check => Declared_Laws.First_Digests_Of_Nothing'Access,
       Key => Fourcc_Key, Pins => S (Declared_Laws.Pins_First_Digests_Of_Nothing), others => <>),
      (Name => S ("print_words"),
       Statement => S ("the values of the words of the print record whose roles are not known, by field, equal the pinned table"),
       Needs => Tables ([T_Print]), Check => Declared_Laws.Print_Words'Access, Key => Field_Key,
       Pins => S (Declared_Laws.Pins_Print_Words), others => <>),
      (Name => S ("history_words"),
       Statement => S ("the values of the words of the history record whose roles are not known, by field, equal the pinned table"),
       Needs => Tables ([T_History]), Check => Declared_Laws.History_Words'Access, Key => Field_Key,
       Pins => S (Declared_Laws.Pins_History_Words), others => <>),
      (Name => S ("save_record_words"),
       Statement => S ("the word at offset 44 of every save record repeats the word at offset 40; the values of those at 40 and 48, by field, equal the pinned table"),
       Needs => Tables ([T_Save_Record]), Check => Declared_Laws.Save_Record_Words'Access, Key => Field_Key,
       Pins => S (Declared_Laws.Pins_Save_Record_Words), others => <>),
      (Name => S ("metafile_bitmaps_framed"),
       Statement => S ("every metafile record of type 76 or 81 is read as its fixed words, its bitmap info and its bits, with nothing left, and every bitmap info begins with the little-endian word 40; such records, by type, number as the pinned table"),
       Needs => Tables ([T_Metafile_Record]), Check => Declared_Laws.Metafile_Bitmaps_Framed'Access,
       Pins => S (Declared_Laws.Pins_Metafile_Bitmaps_Framed), others => <>),
      (Name => S ("metafile_comments_framed"),
       Statement => S ("every metafile record of type 70 is read as seven words, a Windows metafile and fewer than four zero bytes, and every such metafile begins with the little-endian u16 values 1 and 9 and ends with the bytes 03 00 00 00 00 00; such records number as the pinned table"),
       Needs => Tables ([T_Metafile_Record]), Check => Declared_Laws.Metafile_Comments_Framed'Access, Pins => S ("70=5"),
       others => <>),
      (Name => S ("metafile_records_in_words"),
       Statement => S ("every metafile record of type 9, 10, 11, 17 to 20, 24, 25, 37, 38, 48, 49, 14 or 75 is read as little-endian words with nothing left: two for types 9 to 11, five for 38, one for the others of fixed size; for 49 a handle, a word of the version 0x300 in its low half and an entry count in its high half, then that many entries; for 14 an entry count, the offset 16, that many entries and the record's size, the count that of its metafile's header; for 75 a region size, a mode and a region of that size, empty or a 32-byte header and that many 16-byte rectangles as the header counts; such records, by type, number as the pinned table"),
       Needs => Tables ([T_Metafile, T_Metafile_Record, T_Word]),
       Check => Declared_Laws.Metafile_Records_In_Words'Access,
       Pins => S (Declared_Laws.Pins_Metafile_Records_In_Words), others => <>),
      (Name => S ("text_record_words"),
       Statement => S ("the values of the words at offsets 0, 44 and 52 to 68 of the text records, by field, equal the pinned table"),
       Needs => Tables ([T_Text_Record]), Check => Declared_Laws.Text_Record_Words'Access, Key => Field_Key,
       Pins => S (Declared_Laws.Pins_Text_Record_Words), others => <>),
      (Name => S ("save_record_tails"), Statement => S ("the number of save records of each tail form equals the pinned table"),
       Needs => Tables ([T_Save_Record]), Check => Declared_Laws.Save_Record_Tails'Access, Key => Enum_Key,
       Key_Enum => S ("lw_save_tail"), Pins => S (Declared_Laws.Pins_Save_Record_Tails), others => <>),
      (Name => S ("save_record_guids"),
       Statement => S ("the 16 bytes at offsets 52, 80 and 120 of the save records, each a version-4 GUID in Microsoft's byte order or in the big-endian order, 16 zero bytes, or other, number as the pinned table"),
       Needs => Tables ([T_Save_Record]), Check => Declared_Laws.Save_Record_Guids'Access, Key => Named_Key,
       Key_Enum => S (Declared_Laws.Guid_Kind_Names), Pins => S (Declared_Laws.Pins_Save_Record_Guids), others => <>),
      (Name => S ("save_record_digests"),
       Statement => S ("the 16 bytes at offset 144 of the save records, the MD5 digest of no bytes, 16 zero bytes or other, number as the pinned table"),
       Needs => Tables ([T_Save_Record]), Check => Declared_Laws.Save_Record_Digests'Access, Key => Named_Key,
       Key_Enum => S (Declared_Laws.Digest_Kind_Names), Pins => S (Declared_Laws.Pins_Save_Record_Digests), others => <>),
      (Name => S ("save_record_tail_words"),
       Statement => S ("the values of the words of the save record's tail, by field, with 0 for a word its tail form leaves out, equal the pinned table"),
       Needs => Tables ([T_Save_Record]), Check => Declared_Laws.Save_Record_Tail_Words'Access, Key => Field_Key,
       Pins => S (Declared_Laws.Pins_Save_Record_Tail_Words), others => <>),
      (Name => S ("image_lengths_follow"),
       Statement => S ("in every image but the header form, the word at offset 12 is the number of bytes of the body after offset 16 and the word at offset 18 the number after offset 22"),
       Needs => Tables ([T_Image, T_Coverage]), Check => Declared_Laws.Image_Lengths_Follow'Access, others => <>),
      (Name => S ("image_words"),
       Statement => S ("the values of the half-words and words of the image head whose roles are not known, by field, equal the pinned table"),
       Needs => Tables ([T_Image]), Check => Declared_Laws.Image_Words'Access, Key => Field_Key,
       Pins => S (Declared_Laws.Pins_Image_Words), others => <>),
      (Name => S ("small_sections_hold"),
       Statement => S ("every HLPX and HLPU section is one little-endian word 1 and every PALM one such word 0, every GCPR section 13 zero bytes, every FLAG section one byte, 0 or 2, and every HLPW section a counted text and zero fill; the sections of each of those tags equal the pinned table"),
       Needs => Tables ([T_Section, T_Number_Block, T_Text_Block, T_Word]), Check => Declared_Laws.Small_Sections_Hold'Access,
       Key => Fourcc_Key, Pins => S (Declared_Laws.Pins_Small_Sections_Hold),
       others => <>),
      (Name => S ("link_words_by_slot"),
       Statement => S ("the number parts of each link slot read as big-endian words, half-words and bytes, by slot, equal the pinned table"),
       Needs => Tables ([T_Link_Part]), Check => Declared_Laws.Link_Words_By_Slot'Access, Key => Enum_Key,
       Key_Enum => S ("lw_link_slot"),
       Pins => S ("path_empty_tail=34239;basic_tail=107371;vi_reference=208194;typed_tail=76329;fixed_skip=2236" &
                  ";api_cache_head=38644;api_cache=75069;file_tail=57"),
       others => <>),
      (Name => S ("link_guids"),
       Statement => S ("every guid part of a link is 36 characters, lowercase hexadecimal digits in groups of 8, 4, 4, 4 and 12 joined by hyphens; the guid parts equal the pinned count"),
       Needs => Tables ([T_Link_Part]), Check => Declared_Laws.Link_Guids'Access, Key => Enum_Key,
       Key_Enum => S ("lw_link_slot"), Pins => S ("guid=4962"), others => <>),
      (Name => S ("lpth_paths"),
       Statement => S ("every LPTH section is a count and that many PTH0 paths, to its end; the paths of each path type equal the pinned table"),
       Needs => Tables ([T_Section, T_Text_Block, T_Word]), Check => Declared_Laws.Lpth_Paths'Access,
       Pins => S (Declared_Laws.Pins_Lpth_Paths), others => <>),
      (Name => S ("path_sections"),
       Statement => S ("every PATH section is one PTH0 path, read to its end; the paths of each path type equal the pinned table"),
       Needs => Tables ([T_Section, T_Text_Block]), Check => Declared_Laws.Path_Sections'Access, Pins => S ("0=3;1=14"),
       others => <>),
      (Name => S ("rtmp_paths"),
       Statement => S ("every RTMP section is one PTH0 path, read to its end, whose last component ends in .rtm; the paths of each path type equal the pinned table"),
       Needs => Tables ([T_Section, T_Text_Block, T_Text]), Check => Declared_Laws.Rtmp_Paths'Access, Pins => S ("1=3"),
       others => <>),
      (Name => S ("string_list_sections"),
       Statement => S ("every STR# section is a u16 count and that many Pascal strings, to its end; its texts, empty (0) and not (1), equal the pinned table"),
       Needs => Tables ([T_Section, T_Text_Block, T_Text]), Check => Declared_Laws.String_List_Sections'Access,
       Pins => S ("0=355;1=27"), others => <>),
      (Name => S ("fprt_rectangles"),
       Statement => S ("every FPRT section is six big-endian u16 values, the second 0 and the last four a rectangle, top, left, bottom and right as signed values, with top <= bottom and left <= right; the sections by their first value equal the pinned table"),
       Needs => Tables ([T_Section, T_Number_Block, T_Word]), Check => Declared_Laws.Fprt_Rectangles'Access,
       Key => Hex_Key, Pins => S ("0x800=19"), others => <>),
      (Name => S ("gtmi_pairs"),
       Statement => S ("every GTMI section is big-endian u32 values to its end: a count and that many pairs, the first value of each pair greater than that of the pair before; the sections by their count equal the pinned table"),
       Needs => Tables ([T_Section, T_Number_Block, T_Word]), Check => Declared_Laws.Gtmi_Pairs'Access,
       Pins => S ("1=38;2=6;3=1;5=1;9=1;13=1"), others => <>),
      (Name => S ("hbin_entries"),
       Statement => S ("every HBIN section is big-endian u32 values to its end: 1, a count and that many entries of five values, in a document that also holds an HBUF section; the sections by their count equal the pinned table"),
       Needs => Tables ([T_Section, T_Number_Block, T_Word]), Check => Declared_Laws.Hbin_Entries'Access,
       Pins => S ("1=13;2=4;41=1;42=1;44=1;50=2"), others => <>),
      (Name => S ("vims_pairs"),
       Statement => S ("every VIMS section is big-endian u16 values to its end: 0xffff, 0, a count and that many pairs, exactly one value of each pair 0xffff; the sections by their count equal the pinned table"),
       Needs => Tables ([T_Section, T_Number_Block, T_Word]), Check => Declared_Laws.Vims_Pairs'Access,
       Pins => S ("0=9;1=17;2=9;3=6;4=1"), others => <>),
      (Name => S ("directory_members"),
       Statement => S ("every ADir section is a directory of version 2 whose words at offsets 0, 12 and 16 are zero, with one entry per UCRF section of its document; each entry names a UCRF section by its id and by its name, its words at offsets 16 and 20 are zero and the stage byte of its version is 0x80; where that section holds a file, the entry's kind is the file's kind and the major byte of its version that of the file's; the entries by kind equal the pinned table"),
       Needs => Tables ([T_Section, T_Directory, T_Directory_Entry]), Check => Declared_Laws.Directory_Members'Access,
       Key => Fourcc_Key, Pins => S ("CLIB=2;LIBR=19;LVCC=64;LVIN=304;LVXC=14"), others => <>),
      (Name => S ("str_sections_framed"),
       Statement => S ("the STR sections held by each table equal the pinned table: a flattened variant, a text block, or opaque"),
       Needs => Tables ([T_Section]), Check => Declared_Laws.Str_Sections_Framed'Access, Key => Table_Key,
       Pins => S (Declared_Laws.Pins_Str_Sections_Framed), others => <>),
      (Name => S ("str_pascal_strings"),
       Statement => S ("every STR section held as a text block is one Pascal string filling the section; those of each section id equal the pinned table"),
       Needs => Tables ([T_Section, T_Text_Block]), Check => Declared_Laws.Str_Pascal_Strings'Access,
       Pins => S (Declared_Laws.Pins_Str_Pascal_Strings), others => <>),
      (Name => S ("tag_values_framed"),
       Statement => S ("every value of a VI tag store is one flattened variant or none; the values that are none, by the store's framing, equal the pinned table"),
       Needs => Tables ([T_Tag_Store, T_Tag_Entry]), Check => Declared_Laws.Tag_Values_Framed'Access, Key => Enum_Key,
       Key_Enum => S ("lw_tag_value_framing"), Pins => S (Declared_Laws.Pins_Tag_Values_Framed), others => <>),
      (Name => S ("variant_versions"),
       Statement => S ("the number of flattened variants whose version word has the major version of the file's save record, and of those whose has another, equals the pinned table"),
       Needs => Tables ([T_Variant, T_Save_Record]), Check => Declared_Laws.Variant_Versions'Access, Key => Named_Key,
       Key_Enum => S (Declared_Laws.Variant_Version_Names), Pins => S (Declared_Laws.Pins_Variant_Versions),
       others => <>),
      (Name => S ("icon_edits_framed"),
       Statement => S ("every value of the tag NI_IconEditor in a VI tag store is a flattened variant whose string bytes are either framed into one icon edit or classed; no other value and no attribute has an icon edit, and a variant with one has no classed bytes; the values of each kind equal the pinned table"),
       Needs => Tables ([T_Tag_Store, T_Tag_Entry, T_Variant, T_Icon_Edit]), Check => Declared_Laws.Icon_Edits_Framed'Access,
       Key => Named_Key, Key_Enum => S (Declared_Laws.Icon_Value_Names),
       Pins => S (Declared_Laws.Pins_Icon_Edits_Framed), others => <>),
      (Name => S ("icon_layer_forms"),
       Statement => S ("the layers of icon edits whose picture takes each form equal the pinned table; a picture read as one drawing instruction holds at least (bottom - top) * (right - left) * depth / 8 bytes of pixels, and has a mask only for opcode 0x28"),
       Needs => Tables ([T_Icon_Layer]), Check => Declared_Laws.Icon_Layer_Forms'Access, Key => Enum_Key,
       Key_Enum => S ("lw_icon_picture_form"), Pins => S (Declared_Laws.Pins_Icon_Layer_Forms), others => <>),
      (Name => S ("icon_edit_layer_counts"),
       Statement => S ("the icon edits of each layer count equal the pinned table"),
       Needs => Tables ([T_Icon_Edit]), Check => Declared_Laws.Icon_Edit_Layer_Counts'Access,
       Pins => S (Declared_Laws.Pins_Icon_Edit_Layer_Counts), others => <>),
      (Name => S ("variant_strings_classed"),
       Statement => S ("the value of a flattened variant is classed exactly when its top-level type is a string, code 0x30, holding a byte below 0x20 but tab, line feed and carriage return; then data holds the string's length word alone and the classed bytes follow it, or an icon edit frames them; the string variants of each kind equal the pinned table"),
       Needs => Tables ([T_Variant, T_Type_Pool, T_Type, T_Word]), Check => Declared_Laws.Variant_Strings_Classed'Access,
       Key => Named_Key, Key_Enum => S (Declared_Laws.Variant_String_Names),
       Pins => S (Declared_Laws.Pins_Variant_Strings_Classed), others => <>),
      (Name => S ("variant_type_counts"),
       Statement => S ("every flattened variant owns one type pool, of grammar LW_GRAMMAR_VARIANT, whose top-level list holds at most one type; the variants of each type count equal the pinned table"),
       Needs => Tables ([T_Variant, T_Type_Pool]), Check => Declared_Laws.Variant_Type_Counts'Access,
       Pins => S (Declared_Laws.Pins_Variant_Type_Counts), others => <>),
      (Name => S ("variant_attribute_counts"),
       Statement => S ("no attribute of a flattened variant has attributes; the variants of each attribute count equal the pinned table"),
       Needs => Tables ([T_Variant]), Check => Declared_Laws.Variant_Attribute_Counts'Access,
       Pins => S (Declared_Laws.Pins_Variant_Attribute_Counts), others => <>));

   function All_Laws return Law_List_Ref is (new Law_List'(Registry.all & Derived_Laws.Catalogue_Laws & Derived_Laws.Object_Laws & Derived_Laws.Text_Laws & Derived_Laws.View_Link_Laws
                                                         & Graph_Laws.Structure_Laws
                                                         & Graph_Laws.Constant_Laws
                                                         & Node_Laws.Node_Laws
                                                         & Node_Laws.Wire_Laws
                                                         & Pane_Laws.Pane_Laws
                                                         & Draw_Laws.Draw_Laws
                                                         & Text_Laws.Coverage_Laws
                                                         & Text_Laws.Encoding_Laws));

end Stored_Laws;
