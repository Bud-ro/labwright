with Lw.Type_Write; use Lw.Type_Write;
with Lw.Typed;
with Lw.Typed_Validate;
with Lw.Declared;
with Lw.Row_Places; use Lw.Row_Places;

package body Lw.Edit_Order is

   Section_Body_Field : constant := 7;

   function On_Section (R : Big; Broken : Rule) return Refusal is
     ((Table => Code (T_Section), Field => Section_Body_Field, Row => U32 (R mod 2 ** 32), Rule => U32 (Code (Broken))));

   function Owner_Of
     (S : Section_Row; Pools : Pool_Array; Maps : Map_Array; Heap_Types : Heap_Types_Array; Store : Byte_Array;
      Where : Region_Map) return Big
   with
     Pre => Pools'First = 0 and then Maps'First = 0 and then Heap_Types'First = 0
   is
      Head : constant Big := Big (S.Head);
      T    : Table_Id;
   begin
      if S.Body_Table = Code (T_Type_Pool) then
         return (if Head < Pools'Length then Big (Pools (Head).Section) else -1);
      elsif S.Body_Table = Code (T_Type_Map) then
         return (if Head < Maps'Length then Big (Maps (Head).Section) else -1);
      elsif S.Body_Table = Code (T_Heap_Types) then
         return (if Head < Heap_Types'Length then Big (Heap_Types (Head).Section) else -1);
      elsif Is_Stored_Head (S.Body_Table) then
         T := Table_Id'Val (S.Body_Table);
         if T in Stored and then Head < Count (Where, T) then
            return Big (Get (Load (Store, Where, T, Head), Word_At (0)));
         end if;
      end if;
      return -1;
   end Owner_Of;

   procedure Check
     (Sections    : Section_Array;
      Deviations  : Deviation_Array;
      Type_Rows   : Type_Array;
      Word_Rows   : Word_Array;
      Text_Rows   : Text_Array;
      Pools       : Pool_Array;
      Maps        : Map_Array;
      Entry_Rows  : Entry_Array;
      Heap_Types  : Heap_Types_Array;
      Pool        : Byte_Array;
      Store       : Byte_Array;
      Where       : Region_Map;
      Owned       : in out Byte_Array;
      Type_Dev    : in out U32_Array;
      Earlier     : Boolean;
      Earlier_Why : Refusal;
      Refused     : out Boolean;
      Why         : out Refusal)
   is
      Stage    : constant Phase := Phase_Of (Earlier_Why);
      Own_Row  : Big := -1;
      Encoder  : Sink;
      No_Bytes : Byte_Array (0 .. 0) := [0];
      No_Marks : Extent_Array (0 .. 0) := [(Table => 0, Field => No_Field, Row => 0, Start => 0, Len => 0)];
      Typed_Refused : Boolean;
      Typed_Why     : Refusal;
   begin
      Refused := True;
      Why := Earlier_Why;
      if Earlier and then Stage = Deviations_Phase then
         return;
      end if;
      for R in Sections'Range loop
         if (Lw.Typed.Is_Typed (Sections (R).Body_Table) or else Is_Stored_Head (Sections (R).Body_Table))
           and then Owner_Of (Sections (R), Pools, Maps, Heap_Types, Store, Where) /= R
         then
            Own_Row := R;
            exit;
         end if;
      end loop;
      if Earlier and then Stage = Section_Loop
        and then (Own_Row < 0 or else Own_Row >= Big (Earlier_Why.Row))
      then
         return;
      end if;
      if Own_Row >= 0 then
         Why := On_Section (Own_Row, Section_Body);
         return;
      end if;
      if Type_Rows'Length > Type_Dev'Length then
         Why := (Table => Code (T_File), Field => 0, Row => 0, Rule => U32 (Code (Row_Range)));
         return;
      end if;
      for T in Type_Rows'Range loop
         Type_Dev (T) := None;
      end loop;
      for D in Deviations'Range loop
         if Deviations (D).Rule = Code (Type_Length) and then Big (Deviations (D).Row) < Type_Rows'Length then
            Type_Dev (Big (Deviations (D).Row)) := U32 (D);
         end if;
      end loop;
      for R in Sections'Range loop
         Encoder := (Pos => 0, Ok => True, Writing => False, Recording => False, Mark_Count => 0);
         if Lw.Typed.Is_Typed (Sections (R).Body_Table) then
            Lw.Typed.Encode_Section
              (Sections (R), Type_Rows, Word_Rows, Text_Rows, Pool, Deviations, Type_Dev, Pools, Maps, Entry_Rows,
               Heap_Types, 0, No_Bytes, No_Marks, Encoder);
         elsif Is_Stored_Head (Sections (R).Body_Table) then
            Lw.Declared.Encode_Body
              (Sections (R), Pool, Word_Rows, Text_Rows, Store, Where, Type_Rows, Deviations, Type_Dev, Pools, 0, No_Bytes,
               No_Marks, Encoder);
         end if;
         if not Encoder.Ok or else Encoder.Pos > U32_Last then
            Why := On_Section (R, Typed_Form);
            return;
         end if;
      end loop;
      Lw.Typed_Validate.Check
        (Sections, Deviations, Type_Rows, Word_Rows, Text_Rows, Pools, Maps, Entry_Rows, Heap_Types, Pool, Owned,
         Type_Dev, Typed_Refused, Typed_Why);
      if Typed_Refused then
         Why := Typed_Why;
         return;
      end if;
      Refused := Earlier;
   end Check;

end Lw.Edit_Order;
