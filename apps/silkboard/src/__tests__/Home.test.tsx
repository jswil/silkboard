import { render, screen } from '@testing-library/react-native';

import Home from '@/app/index';

describe('Home', () => {
  it('renders the app name and example board', async () => {
    await render(<Home />);
    expect(screen.getByText('Silkboard')).toBeTruthy();
    expect(screen.getByText('To do')).toBeTruthy();
    expect(screen.getByTestId('env-status')).toHaveTextContent('Backend not configured');
  });
});
