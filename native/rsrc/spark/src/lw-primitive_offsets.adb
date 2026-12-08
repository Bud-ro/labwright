package body Lw.Primitive_Offsets is

   function Offset_Of (Key : Big; Terminal : Big; Width : Big; Height : Big) return Offset_Hit is
   begin
      for P of Offsets loop
         if P.Key = Key and then Big (P.Terminal) = Terminal and then P.Width = Width and then P.Height = Height then
            return (Found => True, Dx => P.Dx, Dy => P.Dy);
         end if;
      end loop;
      return (Found => False, Dx => 0, Dy => 0);
   end Offset_Of;

end Lw.Primitive_Offsets;
