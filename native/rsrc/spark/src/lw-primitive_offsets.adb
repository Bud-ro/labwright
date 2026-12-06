with Lw.Table_Rows;     use Lw.Table_Rows;
with Lw.Catalogue_Data; use Lw.Catalogue_Data;

package body Lw.Primitive_Offsets is

   function Key_Of (P : Primitive_Terminal_Row) return Big is (if P.By_Class /= 0 then -Big (P.Id) else Big (P.Id));

   function Offset_Of (Key : Big; Terminal : Big; Width : Big; Height : Big) return Offset_Hit is
   begin
      for P of Primitive_Terminal_Rows loop
         if Key_Of (P) = Key and then Big (P.Terminal) = Terminal and then Big (P.Width) = Width
           and then Big (P.Height) = Height
         then
            return (Found => True, Dx => Big (P.Dx), Dy => Big (P.Dy));
         end if;
      end loop;
      return (Found => False, Dx => 0, Dy => 0);
   end Offset_Of;

end Lw.Primitive_Offsets;
