with Lw.Type_Write; use Lw.Type_Write;
with Lw.Typed;

package body Lw.Typed_Validate is

   function At_Field (T : Table_Id; Field : Natural; Row : Big; Broken : Rule) return Refusal is
     ((Table => Code (T), Field => U16 (Field mod 2 ** 16), Row => U32 (Row mod 2 ** 32), Rule => U32 (Code (Broken))));

   Section_Body_Field : constant := 7;

   procedure Check
     (Sections   : Section_Array;
      Deviations : Deviation_Array;
      Type_Rows  : Type_Array;
      Word_Rows  : Word_Array;
      Text_Rows  : Text_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entry_Rows : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Pool       : Byte_Array;
      Owned      : in out Byte_Array;
      Type_Dev   : in out U32_Array;
      Refused    : out Boolean;
      Why        : out Refusal)
   is
      Owners : constant Big := Pools'Length + Maps'Length + Heap_Types'Length;
      S      : Section_Row;
      Head   : Big;
      Slot   : Big;
      Back   : U32;
      Row    : Big;
      T      : Type_Row;
      M      : Type_Map_Row;
      No_Marks : Extent_Array (0 .. 0) := [(Table => 0, Field => No_Field, Row => 0, Start => 0, Len => 0)];
      No_Bytes : Byte_Array (0 .. 0) := [0];
      Encoder  : Sink;
   begin
      Refused := True;
      Why := No_Refusal;
      if Owners > Owned'Length or else Type_Rows'Length > Type_Dev'Length then
         Why := At_Field (T_File, 0, 0, Row_Range);
         return;
      end if;
      for O in 0 .. Owners - 1 loop
         Owned (O) := 0;
      end loop;
      for R in Big range 0 .. Type_Rows'Length - 1 loop
         Type_Dev (R) := None;
      end loop;
      for D in Deviations'Range loop
         Row := Big (Deviations (D).Row);
         if Deviations (D).Rule = Code (Type_Length) and then Row < Type_Rows'Length then
            Type_Dev (Row) := U32 (D);
         end if;
      end loop;
      for R in Sections'Range loop
         S := Sections (R);
         Head := Big (S.Head);
         if Typed.Is_Typed (S.Body_Table) then
            if S.Body_Table = Code (T_Type_Pool) and then Head < Pools'Length then
               Slot := Head;
               Back := Pools (Head).Section;
            elsif S.Body_Table = Code (T_Type_Map) and then Head < Maps'Length then
               Slot := Pools'Length + Head;
               Back := Maps (Head).Section;
            elsif S.Body_Table = Code (T_Heap_Types) and then Head < Heap_Types'Length then
               Slot := Pools'Length + Maps'Length + Head;
               Back := Heap_Types (Head).Section;
            else
               Why := At_Field (T_Section, Section_Body_Field, R, Section_Body);
               return;
            end if;
            if Owned (Slot) /= 0 or else Big (Back) /= R then
               Why := At_Field (T_Section, Section_Body_Field, R, Section_Body);
               return;
            end if;
            Owned (Slot) := 1;
            Encoder := (Pos => 0, Ok => True, Writing => False, Recording => False, Mark_Count => 0);
            Typed.Encode_Section
              (S, Type_Rows, Word_Rows, Text_Rows, Pool, Deviations, Type_Dev, Pools, Maps, Entry_Rows, Heap_Types, 0,
               No_Bytes, No_Marks, Encoder);
            if not Encoder.Ok or else Encoder.Pos > U32_Last or else No_Bytes (0) /= 0 or else No_Marks (0).Len /= 0
            then
               Why := At_Field (T_Section, Section_Body_Field, R, Typed_Form);
               return;
            end if;
         end if;
      end loop;
      for R in Maps'Range loop
         M := Maps (R);
         if M.Form = Code (Indexed) then
            if Big (M.Entries_First) + Big (M.Entries_Count) > Entry_Rows'Length then
               Why := At_Field (T_Type_Map, Map_Field'Pos (F_Entries), R, Row_Range);
               return;
            end if;
            for I in 0 .. Big (M.Entries_Count) - 1 loop
               if Big (Entry_Rows (Big (M.Entries_First) + I).Type_Index) /= Big (M.First) + I then
                  Why := At_Field (T_Type_Map, Map_Field'Pos (F_First), R, Typed_Form);
                  return;
               end if;
            end loop;
         end if;
      end loop;
      for R in Type_Rows'Range loop
         T := Type_Rows (R);
         if T.Shape /= Lw.Types.Code (Shape_Of (T.Code)) then
            Why := At_Field (T_Type, Type_Field'Pos (F_Shape), R, Typed_Form);
            return;
         end if;
         if T.Has_Label > 1 or else (T.Flags and Label_Flag) /= 0 then
            Why := At_Field (T_Type, Type_Field'Pos (F_Flags), R, Typed_Form);
            return;
         end if;
         if T.Has_Label = 0 and then T.Label.Len /= 0 then
            Why := At_Field (T_Type, Type_Field'Pos (F_Label), R, Typed_Form);
            return;
         end if;
      end loop;
      Refused := False;
   end Check;

end Lw.Typed_Validate;
