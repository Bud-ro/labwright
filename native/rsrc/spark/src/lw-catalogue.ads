with Lw.Rows;       use Lw.Rows;
with Lw.Table_Rows; use Lw.Table_Rows;

package Lw.Catalogue with
  Always_Terminates
is

   type Standing is (Unnamed, Shape_Only, Inferred, Confirmed);

   subtype Catalogue_Table is Table_Id range T_Tag .. T_Enum_Value;

   function Slot (T : Catalogue_Table) return Big is (Catalogue_Table'Pos (T) - Catalogue_Table'Pos (Catalogue_Table'First));

   Pool_Slot : constant := Catalogue_Table'Pos (Catalogue_Table'Last) - Catalogue_Table'Pos (Catalogue_Table'First) + 1;

   Last : constant := Index'Last;

   subtype All_Bytes is Bytes (0 .. Last);
   subtype All_Words is Words (0 .. Last);
   subtype All_Tags is Tag_Row_Array (0 .. Last);
   subtype All_Classes is Class_Row_Array (0 .. Last);
   subtype All_Attributes is Attribute_Row_Array (0 .. Last);
   subtype All_Type_Codes is Type_Code_Row_Array (0 .. Last);
   subtype All_Link_Kinds is Link_Kind_Row_Array (0 .. Last);
   subtype All_Named_Codes is Named_Code_Row_Array (0 .. Last);
   subtype All_Primitives is Primitive_Row_Array (0 .. Last);
   subtype All_Terminals is Primitive_Terminal_Row_Array (0 .. Last);
   subtype All_Rules is Rule_Info_Row_Array (0 .. Last);
   subtype All_Enums is Enum_Value_Row_Array (0 .. Last);

   --  Writes the rows of every catalogue table and their texts. Each table's rows and the pool fill up to the
   --  capacity Caps gives at its slot; Counts gives, at the slots of the enumeration table and the pool, the rows
   --  and bytes already written there, and returns at every slot the rows or bytes the whole catalogue takes.
   procedure Fill
     (Tags             : in out All_Tags;
      Classes          : in out All_Classes;
      Attributes       : in out All_Attributes;
      Type_Codes       : in out All_Type_Codes;
      Link_Kinds       : in out All_Link_Kinds;
      Refnum_Kinds     : in out All_Named_Codes;
      Measure_Flavours : in out All_Named_Codes;
      Primitives       : in out All_Primitives;
      Terminals        : in out All_Terminals;
      Rules            : in out All_Rules;
      Enums            : in out All_Enums;
      Pool             : in out All_Bytes;
      Caps             : All_Words;
      Counts           : in out All_Words)
   with Export, Convention => C, External_Name => "lw_spark_catalogue";

end Lw.Catalogue;
